import Foundation

nonisolated enum ServerError: Error, Equatable, Sendable {
    case invalidAddress
    case unreachable(String)
    case insecureConnection
    case notStackyard
    case incorrectPassword
    case tooManyAttempts
    case signedOut
    case server(status: Int, message: String)

    var message: String {
        switch self {
        case .invalidAddress:
            String(localized: "Enter the address you open Stackyard at, for example http://192.168.1.10:8702.")
        case .unreachable(let detail):
            String(localized: "Can't reach the server. Check the address and that this iPhone is on the same network. (\(detail))")
        case .insecureConnection:
            String(localized: "This address needs HTTPS. Use https://, or the server's IP address or a .local name.")
        case .notStackyard:
            String(localized: "That address answered, but it isn't a Stackyard server.")
        case .incorrectPassword:
            String(localized: "Incorrect password.")
        case .tooManyAttempts:
            String(localized: "Too many attempts. Wait 15 minutes, then try again.")
        case .signedOut:
            String(localized: "You were signed out. Sign in again.")
        case .server(_, let message):
            message
        }
    }
}

nonisolated struct AuthStatus: Decodable, Sendable {
    let enabled: Bool
    let authenticated: Bool
    let passwordSet: Bool?
}

/// Talks to one Stackyard server. The server keeps the sign-in in a session
/// cookie; every write must send an Origin that matches the Host.
nonisolated final class ServerClient: Sendable {
    let baseURL: URL
    let origin: String
    let cache: LaunchCache
    private let session: URLSession

    init(baseURL: URL) {
        self.baseURL = baseURL
        cache = LaunchCache(server: baseURL)
        origin = Self.origin(of: baseURL)
        let configuration = URLSessionConfiguration.default
        configuration.httpCookieStorage = .shared
        configuration.httpCookieAcceptPolicy = .always
        configuration.timeoutIntervalForRequest = 15
        configuration.waitsForConnectivity = false
        session = URLSession(configuration: configuration)
    }

    /// Reads what the user typed: adds http:// when no scheme is given and
    /// drops a trailing path and default port.
    static func normalisedURL(_ text: String) -> URL? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/") { text.removeLast() }
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "http://" + text }
        guard var parts = URLComponents(string: text),
              let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = parts.host, !host.isEmpty
        else { return nil }
        parts.scheme = scheme
        if (scheme == "http" && parts.port == 80) || (scheme == "https" && parts.port == 443) { parts.port = nil }
        parts.path = ""
        parts.query = nil
        parts.fragment = nil
        return parts.url
    }

    private static func origin(of url: URL) -> String {
        var parts = URLComponents()
        parts.scheme = url.scheme
        parts.host = url.host()
        parts.port = url.port
        return parts.string ?? url.absoluteString
    }

    func url(_ path: String) -> URL {
        URL(string: path, relativeTo: baseURL)?.absoluteURL ?? baseURL
    }

    // MARK: Requests

    private func send(_ path: String, method: String = "GET", body: Data? = nil, headers: [String: String] = [:]) async throws(ServerError) -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url(path))
        request.httpMethod = method
        request.setValue(origin, forHTTPHeaderField: "Origin")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw ServerError.notStackyard }
            return (data, http)
        } catch let error as ServerError {
            throw error
        } catch let error as URLError where error.code == .appTransportSecurityRequiresSecureConnection {
            throw .insecureConnection
        } catch {
            throw .unreachable(error.localizedDescription)
        }
    }

    private func check(_ data: Data, _ response: HTTPURLResponse) throws(ServerError) {
        switch response.statusCode {
        case 200..<300, 304:
            return
        case 401:
            throw .signedOut
        case 429:
            throw .tooManyAttempts
        default:
            let message = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error
            throw .server(status: response.statusCode, message: message ?? String(localized: "The server answered \(response.statusCode)."))
        }
    }

    private struct ErrorBody: Decodable { let error: String }

    // MARK: Sign-in

    /// Confirms the address is a Stackyard server and reads its sign-in state.
    func authStatus() async throws(ServerError) -> AuthStatus {
        let (data, response) = try await send("/api/auth/check")
        guard response.value(forHTTPHeaderField: "X-Stackyard-Version") != nil,
              let status = try? JSONDecoder().decode(AuthStatus.self, from: data)
        else { throw .notStackyard }
        return status
    }

    func signIn(password: String) async throws(ServerError) {
        let body = try? JSONEncoder().encode(["password": password])
        let (data, response) = try await send("/api/auth/login", method: "POST", body: body)
        if response.statusCode == 401 { throw .incorrectPassword }
        try check(data, response)
    }

    func signOut() async {
        _ = try? await send("/api/auth/logout", method: "POST", body: Data("{}".utf8))
        forgetCookies()
    }

    func forgetCookies() {
        let storage = HTTPCookieStorage.shared
        for cookie in storage.cookies(for: baseURL) ?? [] { storage.deleteCookie(cookie) }
    }

    // MARK: Dashboard

    /// The dashboard config. Returns nil when it has not changed since `etag`.
    func config(etag: String?) async throws(ServerError) -> (config: StackyardConfig, etag: String?, version: String?)? {
        let (data, response) = try await send("/api/config", headers: etag.map { ["If-None-Match": $0] } ?? [:])
        try check(data, response)
        if response.statusCode == 304 { return nil }
        do {
            let config = try JSONDecoder().decode(StackyardConfig.self, from: data)
            return (config, response.value(forHTTPHeaderField: "ETag"), response.value(forHTTPHeaderField: "X-Stackyard-Version"))
        } catch {
            throw .server(status: response.statusCode, message: String(localized: "The server sent a dashboard this app can't read."))
        }
    }

    nonisolated struct SaveReply: Decodable, Sendable {
        struct Named: Decodable, Sendable {
            let id: String
            let label: String
        }
        let rev: Int
        let withheld: [Named]?
        let missing: [Named]?
    }

    /// Replaces the server's config. Fails with status 409 when the server's
    /// revision is newer than `config.rev`.
    func saveConfig(_ config: StackyardConfig) async throws(ServerError) -> SaveReply {
        let body: Data
        do { body = try JSONEncoder().encode(config) } catch { throw .server(status: 0, message: String(localized: "The dashboard couldn't be prepared for saving.")) }
        let (data, response) = try await send("/api/config", method: "POST", body: body)
        try check(data, response)
        guard let reply = try? JSONDecoder().decode(SaveReply.self, from: data) else {
            throw .server(status: response.statusCode, message: String(localized: "The server's answer couldn't be read."))
        }
        return reply
    }

    // MARK: Server actions the web Settings page uses

    private func post(_ path: String, _ body: some Encodable) async throws(ServerError) -> Data {
        let data: Data
        do { data = try JSONEncoder().encode(body) } catch { throw .server(status: 0, message: String(localized: "The request couldn't be prepared.")) }
        let (reply, response) = try await send(path, method: "POST", body: data)
        try check(reply, response)
        return reply
    }

    private struct Empty: Encodable {}

    /// A result of a connection test the server ran. `ok` false keeps the
    /// server's reason.
    nonisolated struct Probe: Decodable, Sendable {
        let ok: Bool
        let version: String?
        let guests: Int?
        let fatal: Bool?
        let hint: String?
        let error: String?
        let kind: String?
    }

    func testDocker(_ url: String) async throws(ServerError) -> Probe {
        struct Body: Encodable { let url: String }
        return try decode(Probe.self, try await post("/api/docker/test", Body(url: url)))
    }

    /// A blank secret tests with the stored one.
    func testProxmox(url: String, tokenId: String, secret: String?, skipTlsVerify: Bool) async throws(ServerError) -> Probe {
        struct Body: Encodable { let url: String; let tokenId: String; let secret: String?; let skipTlsVerify: Bool }
        return try decode(Probe.self, try await post("/api/proxmox/test", Body(url: url, tokenId: tokenId, secret: secret, skipTlsVerify: skipTlsVerify)))
    }

    /// Copies a picture from another site to this server and returns its local address.
    func fetchWallpaper(_ url: String) async throws(ServerError) -> String {
        struct Body: Encodable { let url: String }
        struct Reply: Decodable { let url: String }
        return try decode(Reply.self, try await post("/api/wallpaper/fetch", Body(url: url))).url
    }

    /// True when the container's environment sets the logging level.
    func logLevelFromEnvironment() async -> Bool {
        struct Reply: Decodable { let env: String? }
        guard let data = try? await json("/api/settings/log-level") else { return false }
        return ((try? JSONDecoder().decode(Reply.self, from: data))?.env ?? "").isEmpty == false
    }

    nonisolated struct VersionInfo: Decodable, Sendable {
        let current: String?
        let latest: String?
        let updateAvailable: Bool?
    }

    nonisolated struct PhotoCredit: Decodable, Sendable, Equatable {
        let name: String
        let profile: URL
        let site: URL
    }

    nonisolated struct TodaysPhoto: Decodable, Sendable, Equatable {
        let url: URL?
        let credit: PhotoCredit?
    }

    func todaysPhoto() async -> TodaysPhoto? {
        guard let data = try? await json("/api/wallpaper") else { return nil }
        return try? JSONDecoder().decode(TodaysPhoto.self, from: data)
    }

    func versionInfo() async -> VersionInfo? {
        guard let data = try? await json("/api/version") else { return nil }
        return try? JSONDecoder().decode(VersionInfo.self, from: data)
    }

    /// The backup file as the server writes it.
    func exportConfig() async throws(ServerError) -> Data {
        try await json("/api/config/export")
    }

    nonisolated struct IconHit: Decodable, Sendable, Identifiable {
        struct Variant: Decodable, Sendable { let key: String; let ref: String }
        let ref: String
        let name: String
        let source: String
        let variants: [Variant]
        var id: String { ref }
    }

    func searchIcons(_ query: String) async throws(ServerError) -> [IconHit] {
        struct Reply: Decodable { let results: [IconHit] }
        var parts = URLComponents()
        parts.path = "/api/icons/search"
        parts.queryItems = [URLQueryItem(name: "q", value: query)]
        return try decode(Reply.self, try await json(parts.string ?? "/api/icons/search")).results
    }

    func iconVariants(_ ref: String) async -> [IconHit.Variant] {
        struct Reply: Decodable { let variants: [IconHit.Variant] }
        var parts = URLComponents()
        parts.path = "/api/icons/variants"
        parts.queryItems = [URLQueryItem(name: "ref", value: ref)]
        guard let data = try? await json(parts.string ?? "") else { return [] }
        return (try? JSONDecoder().decode(Reply.self, from: data))?.variants ?? []
    }

    /// Stores a PNG, ICO or SVG and returns the file name an item's icon refers to.
    func uploadIcon(_ file: Data, filename: String, mimeType: String) async throws(ServerError) -> String {
        let boundary = "StackyardBoundary\(UUID().uuidString)"
        var body = Data()
        let safeName = filename.replacingOccurrences(of: "\"", with: "")
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"icon\"; filename=\"\(safeName)\"\r\nContent-Type: \(mimeType)\r\n\r\n".utf8))
        body.append(file)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        let (reply, response) = try await send(
            "/api/icons/upload", method: "POST", body: body,
            headers: ["Content-Type": "multipart/form-data; boundary=\(boundary)"]
        )
        try check(reply, response)
        struct Reply: Decodable { let filename: String }
        return try decode(Reply.self, reply).filename
    }

    nonisolated struct PingResult: Decodable, Sendable {
        let ok: Bool
        let status: Int?
        let error: String?
    }

    func ping(_ url: String, skipTls: Bool) async throws(ServerError) -> PingResult {
        struct Body: Encodable { let url: String; let skipTls: Bool }
        return try decode(PingResult.self, try await post("/api/ping", Body(url: url, skipTls: skipTls)))
    }

    nonisolated struct Guest: Decodable, Sendable, Identifiable, Hashable {
        let vmid: Int
        let name: String?
        let type: String?
        let node: String?
        var id: Int { vmid }
    }

    func proxmoxGuests() async throws(ServerError) -> [Guest] {
        struct Reply: Decodable { let guests: [Guest] }
        return try decode(Reply.self, try await json("/api/proxmox/guests")).guests
    }

    nonisolated struct FoundNumber: Decodable, Sendable, Hashable {
        let path: String
        let value: Double
        let label: String?
        let computed: Bool?
    }

    /// Calls an app's API through the server and lists the numbers in its answer.
    func fetchActivity(url: String, params: JSONValue?, headers: JSONValue?, login: JSONValue?, skipTls: Bool, itemId: String?) async throws(ServerError) -> [FoundNumber] {
        var body: [String: JSONValue] = ["url": .string(url), "skipTls": .bool(skipTls)]
        body["params"] = params
        body["headers"] = headers
        body["login"] = login
        if let itemId { body["itemId"] = .string(itemId) }
        struct Reply: Decodable { let numbers: [FoundNumber]? }
        return try decode(Reply.self, try await post("/api/badge-proxy", body)).numbers ?? []
    }

    func widgetTypes() async throws(ServerError) -> [WidgetManifest] {
        struct Reply: Decodable { let widgets: [WidgetManifest] }
        return try decode(Reply.self, try await json("/api/widgets")).widgets
    }

    /// Options a widget's server code lists for one field, such as devices or places.
    func widgetOptions(widgetId: String?, widgetType: String, endpoint: String, config: [String: JSONValue], row: (key: String, index: Int)?) async throws(ServerError) -> [WidgetField.Option] {
        var body: [String: JSONValue] = [
            "widgetType": .string(widgetType), "endpoint": .string(endpoint), "widgetConfig": .object(config),
        ]
        if let row { body["row"] = .object(["key": .string(row.key), "index": .number(Double(row.index))]) }
        let id = (widgetId ?? "__preview__").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "__preview__"
        struct Reply: Decodable { let options: [WidgetField.Option]? }
        return try decode(Reply.self, try await post("/api/widget-options/\(id)", body)).options ?? []
    }

    nonisolated struct LoginService: Decodable, Sendable, Equatable {
        struct Account: Decodable, Sendable, Equatable, Identifiable {
            let id: String
            let label: String
            let connectedAt: Double?
        }

        let configured: Bool
        let name: String?
        let address: String?
        let clientId: String?
        let callback: String?
        let accounts: [Account]
    }

    func loginService() async throws(ServerError) -> LoginService {
        try decode(LoginService.self, try await json("/api/auth/oidc"))
    }

    /// An empty address removes the service. A change to a stored service needs the current password.
    func saveLoginService(name: String, address: String, clientId: String, clientSecret: String?, callback: String, currentPassword: String?) async throws(ServerError) -> LoginService {
        var body: [String: JSONValue] = ["address": .string(address)]
        if !address.isEmpty {
            body["name"] = .string(name)
            body["clientId"] = .string(clientId)
            body["callback"] = .string(callback)
            if let clientSecret, !clientSecret.isEmpty { body["clientSecret"] = .string(clientSecret) }
        }
        if let currentPassword { body["currentPassword"] = .string(currentPassword) }
        return try decode(LoginService.self, try await post("/api/auth/oidc", body))
    }

    /// The one-time link that starts connecting an account in the system sign-in sheet.
    func connectLoginAccount(currentPassword: String) async throws(ServerError) -> URL {
        struct Body: Encodable { let currentPassword: String; let app = true }
        struct Reply: Decodable { let url: URL }
        return try decode(Reply.self, try await post("/api/auth/oidc/connect", Body(currentPassword: currentPassword))).url
    }

    func removeLoginAccount(_ id: String) async throws(ServerError) -> LoginService {
        struct Body: Encodable { let id: String }
        return try decode(LoginService.self, try await post("/api/auth/oidc/remove", Body(id: id)))
    }

    /// The containers' homepage.* labels, as the server reads them from the socket proxy.
    func dockerLabels() async throws(ServerError) -> JSONValue {
        let reply = try decode([String: JSONValue].self, try await json("/api/docker/labels"))
        return reply["containers"] ?? .array([])
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws(ServerError) -> T {
        do { return try JSONDecoder().decode(type, from: data) } catch {
            throw .server(status: 0, message: String(localized: "The server's answer couldn't be read."))
        }
    }

    func unsplashKeyConfigured() async throws(ServerError) -> Bool {
        struct Reply: Decodable { let configured: Bool }
        return (try? JSONDecoder().decode(Reply.self, from: try await json("/api/settings/unsplash-key")))?.configured ?? false
    }

    /// An empty key removes the stored one.
    func setUnsplashKey(_ key: String) async throws(ServerError) {
        struct Body: Encodable { let apiKey: String }
        _ = try await post("/api/settings/unsplash-key", Body(apiKey: key))
    }

    func nextWallpaper() async throws(ServerError) {
        _ = try await post("/api/wallpaper/next", Empty())
    }

    /// Stores an image on the server and returns the address the config names it by.
    func uploadWallpaper(_ image: Data, filename: String, mimeType: String) async throws(ServerError) -> String {
        let boundary = "StackyardBoundary\(UUID().uuidString)"
        var body = Data()
        let safeName = filename.replacingOccurrences(of: "\"", with: "")
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(safeName)\"\r\nContent-Type: \(mimeType)\r\n\r\n".utf8))
        body.append(image)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        let (reply, response) = try await send(
            "/api/wallpaper/upload", method: "POST", body: body,
            headers: ["Content-Type": "multipart/form-data; boundary=\(boundary)"]
        )
        try check(reply, response)
        struct Reply: Decodable { let url: String }
        guard let url = (try? JSONDecoder().decode(Reply.self, from: reply))?.url else {
            throw .server(status: response.statusCode, message: String(localized: "The server's answer couldn't be read."))
        }
        return url
    }

    /// Sets or changes the password. A first password needs the setup code
    /// from the container log; a change needs the current password.
    func setPassword(_ password: String, current: String?, code: String?) async throws(ServerError) {
        struct Body: Encodable {
            let password: String
            let currentPassword: String?
            let code: String?
        }
        _ = try await post("/api/auth/set-password", Body(password: password, currentPassword: current, code: code))
    }

    /// Turning protection off deletes the stored password, so it needs the current one.
    func setProtection(_ enabled: Bool, current: String?) async throws(ServerError) {
        struct Body: Encodable {
            let enabled: Bool
            let currentPassword: String?
        }
        _ = try await post("/api/auth/toggle", Body(enabled: enabled, currentPassword: current))
    }

    /// Ends every session, this one included.
    func revokeSessions() async throws(ServerError) {
        _ = try await post("/api/auth/revoke-sessions", Empty())
    }

    /// Sends a config document exactly as given, for a backup restore.
    func saveRawConfig(_ document: Data) async throws(ServerError) -> SaveReply {
        let (data, response) = try await send("/api/config", method: "POST", body: document)
        try check(data, response)
        guard let reply = try? JSONDecoder().decode(SaveReply.self, from: data) else {
            throw .server(status: response.statusCode, message: String(localized: "The server's answer couldn't be read."))
        }
        return reply
    }

    /// Whether an uploaded wallpaper the address names is missing on this server.
    func wallpaperMissing(_ path: String) async -> Bool {
        guard path.hasPrefix("/icons/wallpaper/") else { return false }
        var request = URLRequest(url: url(path))
        request.httpMethod = "HEAD"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (_, response) = try? await session.data(for: request) else { return false }
        return (response as? HTTPURLResponse)?.statusCode == 404
    }

    /// Bytes at a URL, or nil on any failure.
    func data(at url: URL) async -> Data? {
        var request = URLRequest(url: url)
        if url.host() == baseURL.host() { request.setValue(origin, forHTTPHeaderField: "Origin") }
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return data
    }

    func json(_ path: String) async throws(ServerError) -> Data {
        let (data, response) = try await send(path)
        try check(data, response)
        return data
    }

    /// One widget's data. The server answers 202 while it fetches; ask again
    /// each second, up to 20 times, like the web dashboard.
    func widgetData(id: String, endpoint: String?, query: [String: String] = [:]) async throws(ServerError) -> Data {
        var parts = URLComponents()
        parts.path = "/api/widget-data/\(id)"
        let items = (endpoint.map { [URLQueryItem(name: "endpoint", value: $0)] } ?? [])
            + query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        parts.queryItems = items.isEmpty ? nil : items
        let path = parts.string ?? parts.path
        for _ in 0..<20 {
            let (data, response) = try await send(path)
            if response.statusCode == 202 {
                try? await Task.sleep(for: .seconds(1))
                continue
            }
            try check(data, response)
            cache.saveWidget(data, LaunchCache.key(id, endpoint, query))
            return data
        }
        throw .server(status: 202, message: String(localized: "The widget's service did not answer in time."))
    }
}
