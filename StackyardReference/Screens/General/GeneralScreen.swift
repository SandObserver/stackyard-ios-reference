import SwiftUI
import UniformTypeIdentifiers

struct GeneralScreen: View {
    @Environment(ConfigStore.self) private var store
    @State private var settingPassword = false
    @State private var confirmPasswordOff = false
    @State private var confirmSignOutAll = false
    @State private var importing: ImportKind?
    @State private var review: ReviewedImport?
    @State private var readingLabels = false
    @State private var notice: Notice?
    @State private var currentPassword = ""
    @State private var restore: ConfigStore.RestorePlan?
    @State private var logLevelFromEnv = false
    @State private var loginSummary: String?
    @State private var guests: Int?

    private struct ProxmoxKey: Equatable {
        let url: String
        let client: ObjectIdentifier?
    }

    private var proxmoxFact: String {
        let host = URL(string: store.config.settings.proxmoxUrl)?.host() ?? String(localized: "Configured")
        guard let guests else { return host }
        return "\(host) · " + String(localized: "\(guests) guests")
    }

    private var monitoringFact: String? {
        let checked = store.config.items.filter(\.healthCheckEnabled)
        guard !checked.isEmpty else { return nil }
        let down = checked.filter { store.unhealthy.contains($0.id) }.map(\.spokenName)
        let state = switch down.count {
        case 0: String(localized: "All are up.")
        case 1: String(localized: "\(down[0]) is down.")
        default: String(localized: "\(down.formatted(.list(type: .and))) are down.")
        }
        return String(localized: "Checking \(checked.count) apps.") + " " + state
    }

    var body: some View {
        @Bindable var store = store
        let settings = store.config.settings

        NavigationStack {
            Form {
                Section {
                    Picker("Language", selection: $store.config.settings.language) {
                        ForEach(Language.all) { language in
                            Text(language.spokenName).tag(language.code)
                        }
                    }
                    .tint(Color.accessibleSecondary)
                }

                Section {
                    Toggle("Health Checks", isOn: $store.config.settings.healthChecks.animation())
                    if settings.healthChecks {
                        Toggle("Show Healthy Badge", isOn: $store.config.settings.showHealthyBadge)
                    }
                } header: {
                    Text("Monitoring")
                } footer: {
                    if settings.healthChecks, let line = monitoringFact {
                        Text(verbatim: line).foregroundStyle(Color.accessibleSecondary)
                    } else {
                        Text("Shows a badge on apps whose container, address or Proxmox guest is down.").foregroundStyle(Color.accessibleSecondary)
                    }
                }

                Section {
                    FieldRow(title: String(localized: "Host IP"), text: $store.config.settings.hostIp)
                        .keyboardType(.numbersAndPunctuation)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    NavigationLink {
                        DockerScreen()
                    } label: {
                        ValueRow(String(localized: "Docker Socket"), value: settings.socketProxyUrl.isEmpty ? String(localized: "Not Set") : String(localized: "Configured"))
                    }
                    NavigationLink {
                        ProxmoxScreen()
                    } label: {
                        ValueRow(String(localized: "Proxmox"), value: settings.proxmoxUrl.isEmpty ? String(localized: "Not Set") : proxmoxFact)
                    }
                } header: {
                    Text("Connections")
                } footer: {
                    Text("Host IP is needed for badges that use this server's own address.").foregroundStyle(Color.accessibleSecondary)
                }

                Section {
                    Toggle("Password Protection", isOn: passwordProtection)
                    if settings.passwordProtection {
                        Button("Change Password…") { settingPassword = true }
                    }
                    if canUseSessions {
                        NavigationLink {
                            LoginServiceScreen()
                        } label: {
                            ValueRow(String(localized: "Login Service"), value: loginSummary ?? "")
                        }
                        .task { await loadLoginSummary() }
                    }
                    NavigationLink {
                        AllowedAddressesScreen()
                    } label: {
                        ValueRow(
                            String(localized: "Allowed Addresses"),
                            value: settings.allowedHosts.isEmpty
                                ? String(localized: "Local Only") : String(localized: "\(settings.allowedHosts.count) Added")
                        )
                    }
                    if canUseSessions {
                        Button("Sign Out All Devices", role: .destructive) { confirmSignOutAll = true }
                    }
                } header: {
                    Text("Security")
                } footer: {
                    if canUseSessions {
                        Text("Login Service adds a button to sign in with your login service. Your password keeps working. Sign Out All Devices signs out every browser and this app.").foregroundStyle(Color.accessibleSecondary)
                    } else {
                        Text("With no password, Stackyard opens only on local addresses and the ones in Allowed Addresses.").foregroundStyle(Color.accessibleSecondary)
                    }
                }

                Section {
                    if let data = try? store.backupData() {
                        ShareLink(
                            item: BackupFile(client: store.client, fallback: data),
                            preview: SharePreview("stackyard-config.json", image: Image("sy-backup"))
                        ) {
                            Text("Export Backup")
                        }
                    }
                    Button("Import Backup…") { importing = .backup }
                    Button("Import from Another Dashboard…") { importing = .foreign }
                    Button {
                        Task { await importDockerLabels() }
                    } label: {
                        LabeledContent("Import from Docker Labels") {
                            if readingLabels { ProgressView() }
                        }
                    }
                    .disabled(!store.isServer || settings.socketProxyUrl.isEmpty || readingLabels)
                } header: {
                    Text("Backup")
                } footer: {
                    Text("Import from Another Dashboard reads Homepage and Dashy files, and Homepage labels on your containers. Widgets become plain links.").foregroundStyle(Color.accessibleSecondary)
                }

                Section {
                    Picker("Logging Level", selection: $store.config.settings.logLevel) {
                        ForEach(LogLevel.allCases) { level in
                            Text(level.title).tag(level)
                        }
                    }
                    .tint(Color.accessibleSecondary)
                } header: {
                    Text("Diagnostics")
                } footer: {
                    Text(logLevelFromEnv
                         ? String(localized: "The container sets the logging level, so this setting has no effect.")
                         : String(localized: "Security events are always logged.")).foregroundStyle(Color.accessibleSecondary)
                }
            }
            .task(id: store.client.map(ObjectIdentifier.init)) {
                await store.refreshAuth()
                logLevelFromEnv = await store.client?.logLevelFromEnvironment() ?? false
            }
            .task(id: ProxmoxKey(url: settings.proxmoxUrl, client: store.client.map(ObjectIdentifier.init))) {
                guard !settings.proxmoxUrl.isEmpty else { return guests = nil }
                guests = try? await store.client?.proxmoxGuests().count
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
            .fileImporter(
                isPresented: Binding(get: { importing != nil }, set: { if !$0 { importing = nil } }),
                allowedContentTypes: importing == .foreign ? [.yaml, .json, .plainText] : [.json],
                allowsMultipleSelection: importing == .foreign
            ) { result in
                let kind = importing
                importing = nil
                switch (kind, result) {
                case (.backup, .success(let urls)):
                    if let url = urls.first { importBackup(.success(url)) }
                case (.backup, .failure(let error)):
                    importBackup(.failure(error))
                case (.foreign, .success(let urls)) where !urls.isEmpty:
                    importForeign(urls)
                default:
                    break
                }
            }
            .sheet(item: $review) { reviewed in
                ImportReview(output: reviewed.output, nothingText: reviewed.nothingText)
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

    /// Sessions exist only while protection is on and a password is stored.
    /// The button name of a set-up service, or Not Set.
    private func loadLoginSummary() async {
        guard let client = store.client else { return }
        guard let service = try? await client.loginService() else { return }
        if service.configured {
            let name = service.name ?? ""
            loginSummary = name.isEmpty ? String(localized: "On") : name
        } else {
            loginSummary = String(localized: "Not Set")
        }
    }

    private var canUseSessions: Bool {
        store.config.settings.passwordProtection && (!store.isServer || store.passwordSet)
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
                notice = .failed(title: String(localized: "Protection Not Turned Off"), message: error.message)
            }
        }
    }

    private func signOutAll() {
        guard store.isServer else { return }
        Task {
            do throws(ServerError) {
                try await store.signOutAllDevices()
            } catch {
                notice = .failed(title: String(localized: "Devices Not Signed Out"), message: error.message)
            }
        }
    }

    private func restoreMessage(_ plan: ConfigStore.RestorePlan) -> String {
        let text = String(localized: "Import \(plan.count) items?") + " " + String(localized: "\(plan.added) added, \(plan.updated) updated, \(plan.deleted) deleted.")
        guard plan.settingsToo else { return text }
        return text + " " + String(localized: "Settings will be replaced with the ones in the file.")
    }

    private func restoreBackup(_ plan: ConfigStore.RestorePlan) {
        Task {
            do throws(ServerError) {
                try await store.restore(plan)
                notice = .imported(count: store.config.items.count)
            } catch {
                if case .server(409, _) = error {
                    notice = .failed(title: String(localized: "Changed Somewhere Else"), message: String(localized: "The dashboard was changed on another device. Nothing was imported."))
                } else {
                    notice = .failed(title: String(localized: "Nothing Imported"), message: error.message)
                }
            }
        }
    }

    private func importBackup(_ result: Result<URL, any Error>) {
        guard case .success(let url) = result else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 2 * 1024 * 1024 {
            notice = .tooLarge
            return
        }
        if store.isServer {
            guard let data = try? Data(contentsOf: url), let plan = store.restorePlan(data) else {
                notice = .badBackup
                return
            }
            if plan.added == 0, plan.updated == 0, plan.deleted == 0, !plan.settingsToo {
                notice = .noChange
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

struct ReviewedImport: Identifiable {
    let id = UUID()
    let output: ForeignImport.Output
    let nothingText: String
}

extension GeneralScreen {
    /// One taken-id set runs through every file, so ids stay unique across the batch.
    func importForeign(_ urls: [URL]) {
        var taken = Set(store.config.items.map(\.id))
        var all = ForeignImport.Output(items: [], skipped: [], notes: [])
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let text = try? String(contentsOf: url, encoding: .utf8) else {
                all.skipped.append(.init(name: url.lastPathComponent, group: "", reason: "file-unknown", detail: nil))
                continue
            }
            let out = ForeignImport.convert(text: text, fileName: url.lastPathComponent, taken: &taken,
                                            untitledFolder: String(localized: "Imported"))
            all.items += out.items
            all.skipped += out.skipped
            all.notes += out.notes
        }
        if urls.count == 1, all.items.isEmpty, all.skipped.count == 1, let only = all.skipped.first, only.reason.hasPrefix("file-") {
            notice = .failed(title: String(localized: "Nothing Imported"),
                             message: "\(urls[0].lastPathComponent): \(ImportReview.skipText(only.reason, only.detail ?? ""))")
            return
        }
        let hasApps = all.items.contains { $0.objectValue?["type"]?.stringValue == "app" }
        if !hasApps, all.skipped.isEmpty {
            notice = .failed(title: String(localized: "Nothing Imported"), message: String(localized: "Nothing to import from those files."))
            return
        }
        review = ReviewedImport(output: all, nothingText: String(localized: "Nothing to import from those files."))
    }

    func importDockerLabels() async {
        guard let client = store.client else { return }
        readingLabels = true
        defer { readingLabels = false }
        do throws(ServerError) {
            var taken = Set(store.config.items.map(\.id))
            let containers = try await client.dockerLabels()
            guard let out = try? ForeignImport.convertDockerLabels(containers, taken: &taken) else {
                notice = .failed(title: String(localized: "Could Not Import"),
                                 message: String(localized: "Docker lists too many containers to import at once."))
                return
            }
            let nothing = String(localized: "No container has both a homepage.name and a homepage.group label.")
            let hasApps = out.items.contains { $0.objectValue?["type"]?.stringValue == "app" }
            if !hasApps, out.skipped.isEmpty {
                notice = .failed(title: String(localized: "Nothing Imported"), message: nothing)
            } else {
                review = ReviewedImport(output: out, nothingText: nothing)
            }
        } catch {
            notice = .failed(title: String(localized: "Could Not Import"), message: error.message)
        }
    }
}

enum Notice: Identifiable {
    case imported(count: Int), badBackup, tooLarge, noChange
    case failed(title: String, message: String)

    var id: String { title }

    var title: String {
        switch self {
        case .imported: String(localized: "Backup Imported")
        case .badBackup: String(localized: "Not a Stackyard Backup")
        case .tooLarge: String(localized: "File Too Large")
        case .noChange: String(localized: "Nothing to Import")
        case .failed(let title, _): title
        }
    }

    var message: String {
        switch self {
        case .imported(let count): String(localized: "The dashboard now has \(count) items.")
        case .badBackup: String(localized: "Choose a file exported from Stackyard.")
        case .tooLarge: String(localized: "A backup can be at most 2 MB.")
        case .noChange: String(localized: "The backup matches this dashboard.")
        case .failed(_, let message): message
        }
    }
}

/// The backup as the server exports it, or the dashboard as loaded for the demo.
nonisolated struct BackupFile: Transferable {
    let client: ServerClient?
    let fallback: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { file in
            if let client = file.client { try await client.exportConfig() } else { file.fallback }
        }
        .suggestedFileName("stackyard-config.json")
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
                String(localized: "Import Configuration?"),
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

private enum ImportKind {
    case backup, foreign
}
