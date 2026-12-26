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
                    Group {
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
                        .foregroundStyle(store.isServer ? Color.accessibleSecondary : Color.accessibleRed)
                        .disabled(store.isServer)
                    if store.isServer {
                        Text("Change the password, login service and sign-ins in Stackyard on the web.")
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
                    Group {
                        Button("Import Backup…") { importingBackup = true }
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
                PasswordSheet(isChange: settings.passwordProtection) {
                    store.config.settings.passwordProtection = true
                }
            }
            .alert("Turn Off Password Protection?", isPresented: $confirmPasswordOff) {
                Button("Turn Off", role: .destructive) {
                    store.config.settings.passwordProtection = false
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The stored password is deleted. Turning protection back on needs a new one.")
            }
            .alert("Sign Out All Devices?", isPresented: $confirmSignOutAll) {
                Button("Sign Out All", role: .destructive) {}
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This device is signed out too.")
            }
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

    private func importBackup(_ result: Result<URL, any Error>) {
        guard case .success(let url) = result else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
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

    var id: String { title }

    var title: String {
        switch self {
        case .imported: "Backup Imported"
        case .badBackup: "Not a Stackyard Backup"
        case .noImporter: "Nothing Imported"
        case .noDocker: "No Docker Connection"
        }
    }

    var message: String {
        switch self {
        case .imported(let count): "The dashboard now has \(count) items."
        case .badBackup: "Choose a file exported from Stackyard."
        case .noImporter: "This reference app has no importer for other dashboards."
        case .noDocker: "This reference app does not connect to Docker."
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
