import Foundation
import Observation

/// Where the dashboard comes from.
nonisolated enum DashboardSource: Equatable, Sendable {
    case demo
    case server(URL)
}

/// Owns the config the screens read and edit. It is either the bundled demo
/// or a Stackyard server's dashboard, which saves back to the server.
@Observable
final class ConfigStore {
    var config: StackyardConfig
    private(set) var source: DashboardSource?
    private(set) var client: ServerClient?
    private(set) var lastError: ServerError?
    private(set) var loading = false
    private(set) var serverVersion: String?
    private(set) var iconLoader: IconLoader?
    private(set) var badges: [String: BadgeReading] = [:]
    private(set) var unhealthy: Set<String> = []
    private(set) var saving = false
    var notice: SaveNotice?
    private var etag: String?
    private var baseline: StackyardConfig?
    private var saveTask: Task<Void, Never>?

    private static let serverKey = "server.url"
    private static let demoKey = "server.demo"

    init(config: StackyardConfig, source: DashboardSource? = .demo) {
        self.config = config
        self.source = source
    }

    var isServer: Bool { client != nil }

    private var isDirty: Bool { baseline != nil && config != baseline }

    /// The store for this launch: the saved server, the demo, or nothing yet.
    static func restored() -> ConfigStore {
        let defaults = UserDefaults.standard
        if let text = defaults.string(forKey: serverKey), let url = URL(string: text) {
            let store = ConfigStore(config: StackyardConfig(), source: .server(url))
            store.client = ServerClient(baseURL: url)
            return store
        }
        let demo = defaults.bool(forKey: demoKey)
        return ConfigStore(config: demo ? demoConfig() : StackyardConfig(), source: demo ? .demo : nil)
    }

    static func demo() -> ConfigStore {
        ConfigStore(config: demoConfig())
    }

    private static func demoConfig() -> StackyardConfig {
        (try? load(from: Bundle.main)) ?? StackyardConfig()
    }

    nonisolated static func load(from bundle: Bundle) throws -> StackyardConfig {
        guard let url = bundle.url(forResource: "DemoConfig", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode(StackyardConfig.self, from: Data(contentsOf: url))
    }

    func backupData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(config)
    }

    // MARK: Choosing a source

    func useDemo() {
        UserDefaults.standard.removeObject(forKey: Self.serverKey)
        UserDefaults.standard.set(true, forKey: Self.demoKey)
        client = nil
        iconLoader = nil
        baseline = nil
        saveTask?.cancel()
        etag = nil
        lastError = nil
        config = Self.demoConfig()
        source = .demo
    }

    /// Signs in and loads the dashboard. Saves the address, and the password
    /// for signing in again when the session ends.
    func connect(to url: URL, password: String?) async throws(ServerError) {
        let client = ServerClient(baseURL: url)
        let status = try await client.authStatus()
        if status.enabled, !status.authenticated {
            guard let password, !password.isEmpty else { throw .incorrectPassword }
            try await client.signIn(password: password)
        }
        guard let loaded = try await client.config(etag: nil) else { throw .notStackyard }
        Keychain.setPassword(status.enabled ? password : nil, for: url.absoluteString)
        UserDefaults.standard.set(url.absoluteString, forKey: Self.serverKey)
        UserDefaults.standard.removeObject(forKey: Self.demoKey)
        self.client = client
        config = loaded.config
        baseline = loaded.config
        etag = loaded.etag
        serverVersion = loaded.version
        lastError = nil
        source = .server(url)
        await loadIcons(client)
    }

    private struct LocalIcons: Decodable {
        let files: [String]
        let demo: Bool?
    }

    private func loadIcons(_ client: ServerClient) async {
        let local = (try? await client.json("/api/icons/local")).flatMap { try? JSONDecoder().decode(LocalIcons.self, from: $0) }
        iconLoader = IconLoader(client: client, localFiles: Set(local?.files ?? []), proxied: local?.demo != true)
    }

    func disconnect() async {
        if let client {
            await client.signOut()
            Keychain.setPassword(nil, for: client.baseURL.absoluteString)
        }
        UserDefaults.standard.removeObject(forKey: Self.serverKey)
        UserDefaults.standard.removeObject(forKey: Self.demoKey)
        client = nil
        iconLoader = nil
        baseline = nil
        saveTask?.cancel()
        etag = nil
        lastError = nil
        config = StackyardConfig()
        source = nil
    }

    /// Reloads the server's dashboard. Signs in again with the saved password
    /// when the session has ended.
    func refresh() async {
        guard let client, !loading, !saving, !isDirty else { return }
        loading = true
        defer { loading = false }
        do {
            try await reload(client)
        } catch .signedOut {
            guard let password = Keychain.password(for: client.baseURL.absoluteString) else {
                lastError = .signedOut
                return
            }
            do {
                try await client.signIn(password: password)
                etag = nil
                try await reload(client)
            } catch {
                lastError = error
            }
        } catch {
            lastError = error
        }
    }

    // MARK: Saving

    /// Saves a server dashboard shortly after the last edit, as iOS Settings
    /// applies changes without a Save button.
    func scheduleSave() {
        guard isServer, isDirty else { return }
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            await save()
        }
    }

    private func save() async {
        guard let client, let base = baseline, config != base, !saving else { return }
        saving = true
        defer { saving = false }
        let sending = config
        do {
            let reply = try await client.saveConfig(sending)
            var saved = sending
            saved.rev = reply.rev
            if config == sending { config = saved } else { config.rev = reply.rev }
            baseline = saved
            let lost = (reply.withheld ?? []) + (reply.missing ?? [])
            if !lost.isEmpty {
                notice = .secretsNotKept(lost.map(\.label))
            }
            if config != saved { scheduleSave() }
        } catch {
            if case .server(409, _) = error {
                notice = .changedElsewhere
            } else {
                notice = .notSaved(error.message)
            }
            baseline = nil
            etag = nil
            if let loaded = try? await client.config(etag: nil) {
                config = loaded.config
                baseline = loaded.config
                etag = loaded.etag
            }
        }
    }

    func badge(for item: Item) -> BadgeVisual? {
        guard isServer else { return nil }
        return BadgeVisual.of(item, settings: config.settings, unhealthy: unhealthy, badges: badges, items: config.items)
    }

    /// Polls like the web dashboard while the app is active: the config every
    /// 15 s, badges every 20 s and health every 30 s.
    func pollLive() async {
        var last: [String: Date] = [:]
        func due(_ key: String, _ seconds: Double) -> Bool {
            let now = Date()
            guard now.timeIntervalSince(last[key] ?? .distantPast) >= seconds else { return false }
            last[key] = now
            return true
        }
        while !Task.isCancelled, let client {
            if due("config", 15) { await refresh() }
            if due("badges", 20) { await loadBadges(client) }
            if due("health", 30) { await loadHealth(client) }
            try? await Task.sleep(for: .seconds(5))
        }
    }

    private struct BadgeEntry: Decodable {
        let value: Double?
        let values: [Double]?
        let error: String?
        let kind: String?
    }

    private func loadBadges(_ client: ServerClient) async {
        guard let data = try? await client.json("/api/badges"),
              let entries = try? JSONDecoder().decode([String: BadgeEntry].self, from: data)
        else { return }
        var next: [String: BadgeReading] = [:]
        for (id, entry) in entries {
            if entry.error != nil || entry.kind != nil || !(entry.value?.isFinite ?? false) {
                next[id] = BadgeReading(value: badges[id]?.value, values: badges[id]?.values, failed: true)
            } else {
                next[id] = BadgeReading(value: entry.value, values: entry.values)
            }
        }
        if next != badges { badges = next }
    }

    private struct HealthEntry: Decodable { let unhealthy: Bool? }

    private func loadHealth(_ client: ServerClient) async {
        guard let data = try? await client.json("/api/health"),
              let entries = try? JSONDecoder().decode([String: HealthEntry].self, from: data)
        else { return }
        let next = Set(entries.filter { $0.value.unhealthy == true }.keys)
        if next != unhealthy { unhealthy = next }
    }

    private func reload(_ client: ServerClient) async throws(ServerError) {
        if let loaded = try await client.config(etag: etag) {
            config = loaded.config
            baseline = loaded.config
            etag = loaded.etag
            serverVersion = loaded.version
        }
        lastError = nil
        if iconLoader == nil { await loadIcons(client) }
    }
}

nonisolated enum SaveNotice: Identifiable, Equatable, Sendable {
    case changedElsewhere
    case notSaved(String)
    case secretsNotKept([String])

    var id: String { title }

    var title: String {
        switch self {
        case .changedElsewhere: "Changed Somewhere Else"
        case .notSaved: "Change Not Saved"
        case .secretsNotKept: "Enter Credentials Again"
        }
    }

    var message: String {
        switch self {
        case .changedElsewhere:
            "The dashboard was changed on another device. Your last change wasn't saved. The latest dashboard is shown."
        case .notSaved(let reason):
            "\(reason) The dashboard was reloaded from the server."
        case .secretsNotKept(let labels):
            "The stored credentials for \(labels.formatted(.list(type: .and))) weren't kept, because where they are sent changed. Enter them again in Stackyard on the web."
        }
    }
}
