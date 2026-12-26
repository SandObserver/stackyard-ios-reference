import SwiftUI
import UIKit

extension EnvironmentValues {
    @Entry var iconLoader: IconLoader?
}

/// Loads app icons the way the web dashboard's iconChain does, through the
/// server. UIImage can't draw SVG, so catalogue icons load as PNG and SVG-only
/// icons fall back to the letter tile.
nonisolated final class IconLoader: Sendable {
    private let client: ServerClient
    private let localFiles: Set<String>
    private let proxied: Bool
    private nonisolated(unsafe) let cache = NSCache<NSString, UIImage>()

    private static let sources = ["di", "selfhst", "simple", "lobe"]
    private static let cdnBase = [
        "di": "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons",
        "selfhst": "https://cdn.jsdelivr.net/gh/selfhst/icons",
        "simple": "https://cdn.jsdelivr.net/gh/simple-icons/simple-icons/icons",
        "lobe": "https://cdn.jsdelivr.net/gh/lobehub/lobe-icons/packages/static-svg/icons",
    ]

    init(client: ServerClient, localFiles: Set<String>, proxied: Bool) {
        self.client = client
        self.localFiles = localFiles
        self.proxied = proxied
    }

    func image(for raw: String) async -> UIImage? {
        if let cached = cache.object(forKey: raw as NSString) { return cached }
        for url in chain(raw) {
            guard let data = await client.data(at: url), let image = UIImage(data: data) else { continue }
            cache.setObject(image, forKey: raw as NSString)
            return image
        }
        return nil
    }

    private func localPath(_ filename: String) -> URL? {
        guard localFiles.contains(filename), !filename.lowercased().hasSuffix(".svg"),
              let encoded = filename.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~")))
        else { return nil }
        return client.url("/icons/\(encoded)")
    }

    private func cdn(source: String, slug: String) -> URL? {
        guard source == "di" || source == "selfhst" else { return nil }
        if !proxied {
            return URL(string: "\(Self.cdnBase[source]!)/png/\(slug).png")
        }
        var parts = URLComponents()
        parts.path = "/api/icons/cdn"
        parts.queryItems = [
            URLQueryItem(name: "name", value: slug),
            URLQueryItem(name: "ext", value: "png"),
            URLQueryItem(name: "source", value: source),
        ]
        return parts.string.map { client.url($0) }
    }

    func chain(_ raw: String) -> [URL] {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return [] }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            let filename = String(trimmed.split(separator: "/").last ?? "").components(separatedBy: "?")[0]
            var urls = [localPath(filename)].compactMap { $0 }
            if let catalogue = Self.catalogueRef(trimmed) {
                urls += [cdn(source: catalogue.source, slug: catalogue.slug)].compactMap { $0 }
            } else if !trimmed.lowercased().hasSuffix(".svg"), let url = URL(string: trimmed) {
                urls.append(url)
            }
            return urls
        }
        var name = trimmed
        if let range = name.range(of: #"\.(svg|png)$"#, options: [.regularExpression, .caseInsensitive]) {
            name.removeSubrange(range)
        }
        name = String(name.split(separator: "/").last ?? "").components(separatedBy: "?")[0]
        var urls = [localPath(String(trimmed.split(separator: "/").last ?? ""))].compactMap { $0 }
        let ref = Self.split(name)
        let slug = Self.cdnName(ref.slug)
        if !slug.isEmpty { urls += [cdn(source: ref.source, slug: slug)].compactMap { $0 } }
        return urls
    }

    private static func split(_ raw: String) -> (source: String, slug: String) {
        if let colon = raw.firstIndex(of: ":"), colon > raw.startIndex {
            let source = String(raw[..<colon])
            if sources.contains(source) { return (source, String(raw[raw.index(after: colon)...])) }
        }
        return ("di", raw)
    }

    private static func cdnName(_ name: String) -> String {
        var s = name.trimmingCharacters(in: .whitespaces).lowercased()
        s = s.replacingOccurrences(of: #"[\s_]+"#, with: "-", options: .regularExpression)
        s = s.replacingOccurrences(of: #"-+"#, with: "-", options: .regularExpression)
        s = s.replacingOccurrences(of: #"^-|-$"#, with: "", options: .regularExpression)
        return s
    }

    private static func catalogueRef(_ url: String) -> (source: String, slug: String)? {
        for source in sources {
            let base = cdnBase[source]! + "/"
            guard url.hasPrefix(base) else { continue }
            let rest = String(url.dropFirst(base.count))
            let pattern = source == "simple" || source == "lobe" ? #"^([^/?#]+)\.svg$"# : #"^(?:svg|png)/([^/?#]+)\.(?:svg|png)$"#
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)),
                  let range = Range(match.range(at: 1), in: rest)
            else { return nil }
            return (source, String(rest[range]))
        }
        return nil
    }
}
