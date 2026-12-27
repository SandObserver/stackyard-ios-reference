import Foundation

/// Stackyard's rules for the Allowed Addresses list, as in host-names.js.
nonisolated enum HostNames {
    static let max = 50
    private static let localSuffixes = [".localhost", ".local", ".home.arpa", ".internal"]

    /// The lower-case host name in a typed address, without scheme, port or
    /// path. Nil when it is not a host name or IP address.
    static func hostname(_ value: String) -> String? {
        var s = value.trimmingCharacters(in: .whitespaces).lowercased()
        guard !s.isEmpty, s.count <= 300 else { return nil }
        s = s.replacing(/^[a-z][a-z0-9+.\-]*:\/\//, with: "").replacing(/\/.*$/, with: "")
        if s.hasPrefix("[") {
            guard let end = s.firstIndex(of: "]") else { return nil }
            let rest = s[s.index(after: end)...]
            if !rest.isEmpty, rest.wholeMatch(of: /:\d{1,5}/) == nil { return nil }
            let ip = String(s[s.index(after: s.startIndex)..<end])
            return isIPv6(ip) ? ip : nil
        }
        if isIPv6(s) { return s }
        guard let m = s.wholeMatch(of: /([^:]+)(?::\d{1,5})?/) else { return nil }
        var name = String(m.1)
        if name.hasSuffix(".") { name.removeLast() }
        if name.wholeMatch(of: /\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}/) != nil { return isIPv4(name) ? name : nil }
        let labelOK = name.split(separator: ".", omittingEmptySubsequences: false).allSatisfy {
            $0.wholeMatch(of: /[a-z0-9_\-]{1,63}/) != nil && !$0.hasPrefix("-") && !$0.hasSuffix("-")
        }
        return name.count <= 253 && labelOK ? name : nil
    }

    static func isLocal(_ hostname: String) -> Bool {
        if isIPv4(hostname) || isIPv6(hostname) { return true }
        if hostname == "localhost" || !hostname.contains(".") { return true }
        return localSuffixes.contains { hostname.hasSuffix($0) }
    }

    private static func isIPv4(_ s: String) -> Bool {
        let parts = s.split(separator: ".")
        return parts.count == 4 && parts.allSatisfy { Int($0).map { $0 <= 255 } ?? false }
    }

    private static func isIPv6(_ s: String) -> Bool {
        let bare = s.replacing(/%[\w.\-]+$/, with: "")
        guard bare.contains(":"), bare.wholeMatch(of: /[0-9a-f:.]+/) != nil else { return false }
        var addr = in6_addr()
        return inet_pton(AF_INET6, bare, &addr) == 1
    }
}
