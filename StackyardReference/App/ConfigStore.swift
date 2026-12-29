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
    var config: StackyardConfig { didSet { refreshHome() } }
    private(set) var source: DashboardSource?
    private(set) var client: ServerClient? { didSet { refreshBadges() } }
    /// The items, labels mode and language of `config`. Home reads this, so
    /// other Settings edits do not redraw its tiles.
    private(set) var home = StackyardConfig()
    private(set) var tileBadges: [String: BadgeVisual] = [:]
    private(set) var lastError: ServerError?
    private(set) var loading = false
    private(set) var serverVersion: String?
    /// Whether the server stores a password. Sessions, Sign Out All Devices
    /// and the login service need one.
    private(set) var passwordSet = false
    private(set) var iconLoader: IconLoader?
    private(set) var badges: [String: BadgeReading] = [:] { didSet { refreshBadges() } }
    private(set) var unhealthy: Set<String> = [] { didSet { refreshBadges() } }
    private(set) var widgetTypes: [WidgetManifest] = []
    private(set) var saving = false
    private(set) var heartbeat = 0
    var todaysPhoto: ServerClient.TodaysPhoto?
    var notice: SaveNotice?
    private var etag: String?
    private var baseline: StackyardConfig?
    private var saveTask: Task<Void, Never>?
    @ObservationIgnored let undoManager = UndoManager()

    private static let serverKey = "server.url"
    private static let demoKey = "server.demo"

    init(config: StackyardConfig, source: DashboardSource? = .demo) {
        self.config = config
        self.source = source
        refreshHome()
    }

    private func refreshHome() {
        var next = StackyardConfig(items: config.items)
        next.settings.labelsMode = config.settings.labelsMode
        next.settings.language = config.settings.language
        if next != home { home = next }
        refreshBadges()
    }

    private func refreshBadges() {
        var next: [String: BadgeVisual] = [:]
        if isServer {
            for item in config.items {
                next[item.id] = BadgeVisual.of(item, settings: config.settings, unhealthy: unhealthy, badges: badges, items: config.items)
            }
        }
        if next != tileBadges { tileBadges = next }
    }

    var isServer: Bool { client != nil }

    private var isDirty: Bool { baseline != nil && config != baseline }

    /// The wallpaper settings as the server last confirmed them.
    var savedWallpaper: SavedWallpaper? {
        guard let raw = baseline?.settings.raw else { return nil }
        let background = raw["background"]
        return SavedWallpaper(
            type: background?.objectValue?["type"]?.stringValue ?? "",
            collection: background?.objectValue?["collection"]?.stringValue ?? "",
            pick: raw["wallpaperPick"]?.stringValue ?? ""
        )
    }

    struct SavedWallpaper: Equatable {
        let type: String
        let collection: String
        let pick: String
    }

    /// The store for this launch: the saved server, the demo, or nothing yet.
    static func restored() -> ConfigStore {
        let defaults = UserDefaults.standard
        if let text = defaults.string(forKey: serverKey), let url = URL(string: text) {
            let client = ServerClient(baseURL: url)
            let saved = client.cache.snapshot()
            let store = ConfigStore(config: saved?.config ?? StackyardConfig(), source: .server(url))
            store.client = client
            if let saved {
                store.baseline = saved.config
                store.badges = saved.badges.mapValues { BadgeReading(value: $0.value, values: $0.values, failed: $0.failed) }
                store.unhealthy = Set(saved.unhealthy)
            }
            LaunchCache.current.withLock { $0 = client.cache }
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
        LaunchCache.current.withLock { $0 = nil }
        client = nil
        widgetTypes = []
        iconLoader = nil
        baseline = nil
        saveTask?.cancel()
        undoManager.removeAllActions()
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
        passwordSet = status.passwordSet == true
        lastError = nil
        source = .server(url)
        LaunchCache.current.withLock { $0 = client.cache }
        persist()
        await loadIcons(client)
    }

    /// Keeps what Home shows for the next launch.
    private func persist() {
        guard let client else { return }
        client.cache.save(LaunchCache.Snapshot(
            config: baseline ?? config,
            badges: badges.mapValues { .init(value: $0.value, values: $0.values, failed: $0.failed) },
            unhealthy: unhealthy.sorted()))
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
            client.cache.remove()
        }
        LaunchCache.current.withLock { $0 = nil }
        widgetTypes = []
        UserDefaults.standard.removeObject(forKey: Self.serverKey)
        UserDefaults.standard.removeObject(forKey: Self.demoKey)
        client = nil
        iconLoader = nil
        baseline = nil
        saveTask?.cancel()
        undoManager.removeAllActions()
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

    // MARK: Undo

    /// Changes the dashboard as one step that Shake to Undo can reverse.
    func change(_ name: String, _ body: (inout StackyardConfig) throws -> Void) rethrows {
        let before = config.items
        try body(&config)
        guard config.items != before else { return }
        registerUndo(name, restoring: before)
    }

    private func registerUndo(_ name: String, restoring items: [Item]) {
        let current = config.items
        undoManager.registerUndo(withTarget: self) { store in
            store.registerUndo(name, restoring: current)
            store.config.items = items
        }
        undoManager.setActionName(name)
    }

    // MARK: Saving

    /// Saves a server dashboard shortly after the last edit, as iOS Settings
    /// applies changes without a Save button.
    func scheduleSave() {
        guard isServer, isDirty else { return }
        // Do not cancel a save in flight. The request drops and the
        // dashboard reloads from the server.
        if saving { return }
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
        defer {
            saving = false
            scheduleSave()
        }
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

    // MARK: Server actions

    /// Runs one of the server's own actions, after any unsaved edit lands,
    /// and then reloads the dashboard, which the action may have changed.
    func perform(_ action: (ServerClient) async throws(ServerError) -> Void) async throws(ServerError) {
        guard let client else { return }
        if saving { await saveTask?.value } else { saveTask?.cancel() }
        if isDirty { await save() }
        try await action(client)
        etag = nil
        if let loaded = try? await client.config(etag: nil) {
            config = loaded.config
            baseline = loaded.config
            etag = loaded.etag
        }
    }

    /// Reads the server's password state again.
    func refreshAuth() async {
        guard let client, let status = try? await client.authStatus() else { return }
        passwordSet = status.passwordSet == true
    }

    func unsplashKeyConfigured() async -> Bool {
        (try? await client?.unsplashKeyConfigured()) ?? false
    }

    func setPassword(_ password: String, current: String?, code: String?) async throws(ServerError) {
        try await perform { client throws(ServerError) in
            try await client.setPassword(password, current: current, code: code)
            try await client.setProtection(true, current: current)
        }
        if let client { Keychain.setPassword(password, for: client.baseURL.absoluteString) }
        passwordSet = true
    }

    func turnOffProtection(current: String) async throws(ServerError) {
        try await perform { client throws(ServerError) in try await client.setProtection(false, current: current) }
        if let client { Keychain.setPassword(nil, for: client.baseURL.absoluteString) }
        passwordSet = false
    }

    /// Ends every session. This app is signed out too, as the web page is.
    func signOutAllDevices() async throws(ServerError) {
        guard let client else { return }
        try await client.revokeSessions()
        await disconnect()
    }

    /// What restoring a backup changes, for the confirmation.
    struct RestorePlan {
        let document: [String: Any]
        let count: Int
        let added: Int
        let updated: Int
        let deleted: Int
        let settingsToo: Bool
    }

    func restorePlan(_ data: Data) -> RestorePlan? {
        guard let file = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = file["items"] as? [[String: Any]],
              let live = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(config)) as? [String: Any]
        else { return nil }
        let liveItems = (live["items"] as? [[String: Any]]) ?? []
        func key(_ item: [String: Any]) -> String? { item["id"] as? String }
        func same(_ a: Any?, _ b: Any?) -> Bool {
            guard let a, let b,
                  let x = try? JSONSerialization.data(withJSONObject: a, options: .sortedKeys),
                  let y = try? JSONSerialization.data(withJSONObject: b, options: .sortedKeys)
            else { return a == nil && b == nil }
            return x == y
        }
        let liveById = Dictionary(liveItems.compactMap { i in key(i).map { ($0, i) } }) { first, _ in first }
        let fileIds = Set(items.compactMap(key))
        let added = items.filter { key($0).map { liveById[$0] == nil } ?? true }.count
        let updated = items.filter { i in key(i).flatMap { liveById[$0] }.map { !same($0, i) } ?? false }.count
        let deleted = liveById.keys.filter { !fileIds.contains($0) }.count
        var next = (file["settings"] as? [String: Any]) ?? [:]
        next.removeValue(forKey: "auth")
        if var background = next["background"] as? [String: Any] {
            background.removeValue(forKey: "apiKeySet")
            next["background"] = background
        }
        var now = (live["settings"] as? [String: Any]) ?? [:]
        now.removeValue(forKey: "auth")
        return RestorePlan(
            document: file, count: items.count, added: added, updated: updated, deleted: deleted,
            settingsToo: file["settings"] is [String: Any] && !same(next, now)
        )
    }

    /// Replaces the dashboard with a backup's, as the web page's restore does.
    func restore(_ plan: RestorePlan) async throws(ServerError) {
        try await perform { client throws(ServerError) in
            guard let live = try await client.config(etag: nil) else { return }
            let liveDocument = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(live.config)) as? [String: Any]) ?? [:]
            let file = plan.document
            var settings = file["settings"] as? [String: Any]
            settings?.removeValue(forKey: "auth")
            let backgroundURL = (settings?["background"] as? [String: Any])?["url"] as? String
            if settings != nil, let backgroundURL, await client.wallpaperMissing(backgroundURL) {
                settings?["background"] = (liveDocument["settings"] as? [String: Any])?["background"]
            }
            let fileItems = (file["items"] as? [[String: Any]]) ?? []
            let apps = Set(fileItems.filter { $0["type"] as? String == "app" }.compactMap { $0["id"] as? String })
            let items = fileItems.map { item -> [String: Any] in
                guard item["type"] as? String == "folder" else { return item }
                var folder = item
                folder["children"] = ((item["children"] as? [Any]) ?? []).compactMap { $0 as? String }.filter(apps.contains)
                return folder
            }
            var body: [String: Any] = ["items": items, "settings": settings ?? liveDocument["settings"] ?? [:]]
            body["_rev"] = live.config.rev ?? 0
            if let v = file["_schemaVersion"] { body["_schemaVersion"] = v }
            if let v = file["_schemaMinor"] { body["_schemaMinor"] = v }
            guard let data = try? JSONSerialization.data(withJSONObject: body) else {
                throw .server(status: 0, message: String(localized: "The backup couldn't be prepared."))
            }
            let reply = try await client.saveRawConfig(data)
            let lost = (reply.withheld ?? []) + (reply.missing ?? [])
            if !lost.isEmpty { notice = .secretsNotKept(lost.map(\.label)) }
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
            let slow: Double = ProcessInfo.processInfo.isLowPowerModeEnabled ? 2 : 1
            if due("config", 15 * slow) { await refresh() }
            if due("badges", 20 * slow) { await loadBadges(client) }
            if due("health", 30 * slow) { await loadHealth(client) }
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
        if next != badges {
            badges = next
            persist()
        }
    }

    private struct HealthEntry: Decodable { let unhealthy: Bool? }

    private func loadHealth(_ client: ServerClient) async {
        guard let data = try? await client.json("/api/health"),
              let entries = try? JSONDecoder().decode([String: HealthEntry].self, from: data)
        else { return }
        let next = Set(entries.filter { $0.value.unhealthy == true }.keys)
        if next != unhealthy {
            unhealthy = next
            persist()
        }
    }

    private func reload(_ client: ServerClient) async throws(ServerError) {
        if let loaded = try await client.config(etag: etag) {
            config = loaded.config
            baseline = loaded.config
            etag = loaded.etag
            serverVersion = loaded.version
            persist()
        }
        lastError = nil
        heartbeat += 1
        if iconLoader == nil { await loadIcons(client) }
        if widgetTypes.isEmpty { widgetTypes = (try? await client.widgetTypes()) ?? [] }
    }
}

nonisolated enum SaveNotice: Identifiable, Equatable, Sendable {
    case changedElsewhere
    case notSaved(String)
    case secretsNotKept([String])

    var id: String { title }

    var title: String {
        switch self {
        case .changedElsewhere: String(localized: "Changed Somewhere Else")
        case .notSaved: String(localized: "Change Not Saved")
        case .secretsNotKept: String(localized: "Enter Credentials Again")
        }
    }

    var message: String {
        switch self {
        case .changedElsewhere:
            String(localized: "The dashboard was changed on another device. Your last change wasn't saved. The latest dashboard is shown.")
        case .notSaved(let reason):
            reason + " " + String(localized: "The dashboard was reloaded from the server.")
        case .secretsNotKept(let labels):
            String(localized: "The stored credentials for \(labels.formatted(.list(type: .and))) weren't kept, because where they are sent changed. Enter them again in Stackyard on the web.")
        }
    }
}
