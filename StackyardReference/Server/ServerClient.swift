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
            "Enter the address you open Stackyard at, for example http://192.168.1.10:8702."
        case .unreachable(let detail):
            "Can't reach the server. Check the address and that this iPhone is on the same network. (\(detail))"
        case .insecureConnection:
            "This address needs HTTPS. Use https://, or the server's IP address or a .local name."
        case .notStackyard:
            "That address answered, but it isn't a Stackyard server."
        case .incorrectPassword:
            "Incorrect password."
        case .tooManyAttempts:
            "Too many attempts. Wait 15 minutes, then try again."
        case .signedOut:
            "You were signed out. Sign in again."
        case .server(_, let message):
            message
        }
    }
}

nonisolated struct AuthStatus: Decodable, Sendable {
    let enabled: Bool
    let authenticated: Bool
}

/// Talks to one Stackyard server. The server keeps the sign-in in a session
/// cookie; every write must send an Origin that matches the Host.
nonisolated final class ServerClient: Sendable {
    let baseURL: URL
    let origin: String
    private let session: URLSession

    init(baseURL: URL) {
        self.baseURL = baseURL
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
            throw .server(status: response.statusCode, message: message ?? "The server answered \(response.statusCode).")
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
            throw .server(status: response.statusCode, message: "The server sent a dashboard this app can't read.")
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
        do { body = try JSONEncoder().encode(config) } catch { throw .server(status: 0, message: "The dashboard couldn't be prepared for saving.") }
        let (data, response) = try await send("/api/config", method: "POST", body: body)
        try check(data, response)
        guard let reply = try? JSONDecoder().decode(SaveReply.self, from: data) else {
            throw .server(status: response.statusCode, message: "The server's answer couldn't be read.")
        }
        return reply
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
            return data
        }
        throw .server(status: 202, message: "The widget's service did not answer in time.")
    }
}
