import SwiftUI
import UniformTypeIdentifiers

struct GeneralScreen: View {
    @Environment(ConfigStore.self) private var store
    @State private var settingPassword = false
    @State private var confirmPasswordOff = false
    @State private var confirmSignOutAll = false
    @State private var importingBackup = false
    @State private var importingForeign = false
    @State private var notice: Notice?
    @State private var currentPassword = ""
    @State private var restore: ConfigStore.RestorePlan?

    var body: some View {
        @Bindable var store = store
        let settings = store.config.settings

        NavigationStack {
            Form {
                Section {
                    Picker("Language", selection: $store.config.settings.language) {
                        ForEach(Language.all) { language in
                            Text(language.name).tag(language.code)
                        }
                    }
                    .tint(Color.accessibleSecondary)
                }

                Section(titled: "Monitoring") {
                    Toggle("Health Checks", isOn: $store.config.settings.healthChecks)
                    .tint(Color.success)
                    Toggle("Show Healthy Badge", isOn: $store.config.settings.showHealthyBadge)
                    .tint(Color.success)
                        .disabled(!settings.healthChecks)
                }

                Section(titled: "Connections") {
                    FieldRow(title: "Host IP", text: $store.config.settings.hostIp)
                        .keyboardType(.numbersAndPunctuation)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    NavigationLink {
                        DockerScreen()
                    } label: {
                        ValueRow("Docker Socket", value: settings.socketProxyUrl.isEmpty ? "Not set" : settings.socketProxyUrl)
                    }
                    NavigationLink {
                        ProxmoxScreen()
                    } label: {
                        ValueRow("Proxmox", value: settings.proxmoxUrl.isEmpty ? "Not set" : settings.proxmoxUrl)
                    }
                }

                Section(titled: "Security") {
                    Toggle("Password Protection", isOn: passwordProtection)
                        .tint(Color.success)
                    if settings.passwordProtection {
                        Button("Change Password…") { settingPassword = true }
                    }
                    NavigationLink {
                        LoginServiceScreen()
                    } label: {
                        ValueRow("Login Service", value: "Not set")
                    }
                    .disabled(store.isServer)
                    NavigationLink {
                        AllowedAddressesScreen()
                    } label: {
                        ValueRow(
                            "Allowed Addresses",
                            value: settings.allowedHosts.isEmpty
                                ? "Local addresses only" : settings.allowedHosts.joined(separator: ", ")
                        )
                    }
                    Button("Sign Out All Devices", role: .destructive) { confirmSignOutAll = true }
                        .foregroundStyle(signOutAllOff ? Color.accessibleSecondary : Color.accessibleRed)
                        .disabled(signOutAllOff)
                    if store.isServer {
                        Text(settings.passwordProtection
                            ? "Set up a login service in Stackyard on the web."
                            : "Sign Out All Devices needs password protection. Set up a login service in Stackyard on the web.")
                            .font(.footnote)
                            .foregroundStyle(Color.accessibleSecondary)
                    }
                }

                Section(titled: "Backup") {
                    if let data = try? store.backupData() {
                        ShareLink(
                            item: BackupFile(data: data),
                            preview: SharePreview("Stackyard backup", image: Image("sy-backup"))
                        ) {
                            Text("Export Backup")
                        }
                    }
                    Button("Import Backup…") { importingBackup = true }
                    Group {
                        Button("Import from Another Dashboard…") { importingForeign = true }
                        Button("Import from Docker Labels") { notice = .noDocker }
                    }
                    .disabled(store.isServer)
                }

                Section(titled: "Diagnostics") {
                    Picker("Logging Level", selection: $store.config.settings.logLevel) {
                        ForEach(LogLevel.allCases) { level in
                            Text(level.title).tag(level)
                        }
                    }
                    .tint(Color.accessibleSecondary)
                }
            }
            .navigationTitle("General")
            .settingsCloseButton()
            .sheet(isPresented: $settingPassword) {
                PasswordSheet(
                    isChange: settings.passwordProtection,
                    asksCurrent: store.isServer && settings.passwordProtection,
                    asksCode: store.isServer && !settings.passwordProtection,
                    onSave: savePassword
                )
            }
            .alert("Turn Off Password Protection?", isPresented: $confirmPasswordOff) {
                if store.isServer {
                    SecureField("Current password", text: $currentPassword)
                        .textContentType(.password)
                }
                Button("Turn Off", role: .destructive) { turnOff() }
                Button("Cancel", role: .cancel) { currentPassword = "" }
            } message: {
                Text("The stored password is deleted. Turning protection back on needs a new one.")
            }
            .modifier(ServerDialogs(
                confirmSignOutAll: $confirmSignOutAll,
                restore: $restore,
                signOutAll: signOutAll,
                restoreBackup: restoreBackup,
                restoreMessage: restoreMessage
            ))
            .alert(
                notice?.title ?? "",
                isPresented: Binding { notice != nil } set: { if !$0 { notice = nil } },
                presenting: notice
            ) { _ in
                Button("OK") {}
            } message: { notice in
                Text(notice.message)
            }
            .fileImporter(isPresented: $importingBackup, allowedContentTypes: [.json]) { result in
                importBackup(result)
            }
            .fileImporter(
                isPresented: $importingForeign,
                allowedContentTypes: [.json, .yaml],
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result, !urls.isEmpty { notice = .noImporter }
            }
        }
    }

    /// Turning protection on asks for a password first; turning it off asks
    /// for confirmation.
    private var passwordProtection: Binding<Bool> {
        Binding {
            store.config.settings.passwordProtection
        } set: { on in
            if on { settingPassword = true } else { confirmPasswordOff = true }
        }
    }

    private func savePassword(_ password: String, current: String?, code: String?) async -> String? {
        guard store.isServer else {
            store.config.settings.passwordProtection = true
            return nil
        }
        do throws(ServerError) {
            try await store.setPassword(password, current: current, code: code)
            return nil
        } catch {
            return error.message
        }
    }

    private var signOutAllOff: Bool {
        store.isServer && !store.config.settings.passwordProtection
    }

    private func turnOff() {
        let current = currentPassword
        currentPassword = ""
        guard store.isServer else {
            store.config.settings.passwordProtection = false
            return
        }
        Task {
            do throws(ServerError) {
                try await store.turnOffProtection(current: current)
            } catch {
                notice = .failed(title: "Protection Not Turned Off", message: error.message)
            }
        }
    }

    private func signOutAll() {
        guard store.isServer else { return }
        Task {
            do throws(ServerError) {
                try await store.signOutAllDevices()
            } catch {
                notice = .failed(title: "Devices Not Signed Out", message: error.message)
            }
        }
    }

    private func restoreMessage(_ plan: ConfigStore.RestorePlan) -> String {
        let items = plan.count == 1 ? "1 item" : "\(plan.count) items"
        var text = "Import \(items)? \(plan.added) added, \(plan.updated) updated, \(plan.deleted) deleted."
        if plan.settingsToo { text += " Settings will be replaced with the ones in the file." }
        return text
    }

    private func restoreBackup(_ plan: ConfigStore.RestorePlan) {
        Task {
            do throws(ServerError) {
                try await store.restore(plan)
                notice = .imported(count: store.config.items.count)
            } catch {
                if case .server(409, _) = error {
                    notice = .failed(title: "Changed Somewhere Else", message: "The dashboard was changed on another device. Nothing was imported.")
                } else {
                    notice = .failed(title: "Nothing Imported", message: error.message)
                }
            }
        }
    }

    private func importBackup(_ result: Result<URL, any Error>) {
        guard case .success(let url) = result else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        if store.isServer {
            guard let data = try? Data(contentsOf: url), let plan = store.restorePlan(data) else {
                notice = .badBackup
                return
            }
            restore = plan
            return
        }
        do {
            store.config = try JSONDecoder().decode(StackyardConfig.self, from: Data(contentsOf: url))
            notice = .imported(count: store.config.items.count)
        } catch {
            notice = .badBackup
        }
    }
}

enum Notice: Identifiable {
    case imported(count: Int), badBackup, noImporter, noDocker
    case failed(title: String, message: String)

    var id: String { title }

    var title: String {
        switch self {
        case .imported: "Backup Imported"
        case .badBackup: "Not a Stackyard Backup"
        case .noImporter: "Nothing Imported"
        case .noDocker: "No Docker Connection"
        case .failed(let title, _): title
        }
    }

    var message: String {
        switch self {
        case .imported(let count): "The dashboard now has \(count) items."
        case .badBackup: "Choose a file exported from Stackyard."
        case .noImporter: "This reference app has no importer for other dashboards."
        case .noDocker: "This reference app does not connect to Docker."
        case .failed(_, let message): message
        }
    }
}

nonisolated struct BackupFile: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { file in file.data }
            .suggestedFileName("stackyard-backup.json")
    }
}

private struct ServerDialogs: ViewModifier {
    @Binding var confirmSignOutAll: Bool
    @Binding var restore: ConfigStore.RestorePlan?
    let signOutAll: () -> Void
    let restoreBackup: (ConfigStore.RestorePlan) -> Void
    let restoreMessage: (ConfigStore.RestorePlan) -> String

    func body(content: Content) -> some View {
        content
            .alert("Sign Out All Devices?", isPresented: $confirmSignOutAll) {
                Button("Sign Out All", role: .destructive) { signOutAll() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This device is signed out too.")
            }
            .alert(
                "Import Configuration?",
                isPresented: Binding { restore != nil } set: { if !$0 { restore = nil } },
                presenting: restore
            ) { plan in
                Button("Import", role: plan.deleted > 0 ? .destructive : nil) { restoreBackup(plan) }
                Button("Cancel", role: .cancel) {}
            } message: { plan in
                Text(restoreMessage(plan))
            }
    }
}
