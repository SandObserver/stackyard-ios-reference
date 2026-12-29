import SwiftUI
import UIKit

extension EnvironmentValues {
    @Entry var iconLoader: IconLoader?
}

/// Loads app icons the way the web dashboard's iconChain does, through the
/// server. SVG files are drawn with SVGDrawing.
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
            guard let data = await client.data(at: url) else { continue }
            guard let image = await Self.decode(data) else { continue }
            cache.setObject(image, forKey: raw as NSString)
            client.cache.saveIcon(image, raw: raw)
            return image
        }
        return client.cache.icon(raw)
    }

    @concurrent private static func decode(_ data: Data) async -> UIImage? {
        ImageDecoding.thumbnail(data, longSide: 360) ?? svgImage(data)
    }

    private static func svgImage(_ data: Data, side: CGFloat = 120) -> UIImage? {
        guard let drawing = SVGDrawing(data: data) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { renderer in
            drawing.draw(in: renderer.cgContext, rect: CGRect(x: 0, y: 0, width: side, height: side))
        }
    }

    private func localPath(_ filename: String) -> URL? {
        guard localFiles.contains(filename),
              let encoded = filename.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~")))
        else { return nil }
        return client.url("/icons/\(encoded)")
    }

    private func proxy(source: String, slug: String, ext: String?) -> URL? {
        var parts = URLComponents()
        parts.path = "/api/icons/cdn"
        parts.queryItems = [URLQueryItem(name: "name", value: slug)]
            + (ext.map { [URLQueryItem(name: "ext", value: $0)] } ?? [])
            + [URLQueryItem(name: "source", value: source)]
        return parts.string.map { client.url($0) }
    }

    private static func fileURL(source: String, slug: String, ext: String) -> URL? {
        let base = cdnBase[source]!
        if source == "simple" || source == "lobe" {
            return ext == "svg" ? URL(string: "\(base)/\(slug).svg") : nil
        }
        return URL(string: "\(base)/\(ext)/\(slug).\(ext)")
    }

    func chain(_ raw: String) -> [URL] {
        guard !raw.isEmpty else { return [] }
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
            let filename = String(raw.split(separator: "/").last ?? "").components(separatedBy: "?")[0]
            var urls = [localPath(filename)].compactMap { $0 }
            if proxied, let ref = Self.catalogueRef(raw), let url = proxy(source: ref.source, slug: ref.slug, ext: ref.ext) {
                urls.append(url)
            } else if let url = URL(string: raw) {
                urls.append(url)
            }
            return urls
        }
        var name = raw
        if let range = name.range(of: #"\.(svg|png)$"#, options: [.regularExpression, .caseInsensitive]) {
            name.removeSubrange(range)
        }
        name = String(name.split(separator: "/").last ?? "").components(separatedBy: "?")[0]
        let explicitExt = raw.lastIndex(of: ".").flatMap { $0 > raw.startIndex ? raw[raw.index(after: $0)...].lowercased() : nil }
        var urls = [localPath(String(raw.split(separator: "/").last ?? ""))].compactMap { $0 }
        let ref = Self.split(name)
        let slug = Self.cdnName(ref.slug)
        guard !slug.isEmpty, let encoded = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return urls }
        if proxied {
            urls += [proxy(source: ref.source, slug: slug, ext: explicitExt)].compactMap { $0 }
        } else {
            for ext in ["svg", "png"] where explicitExt == nil || explicitExt == ext {
                urls += [Self.fileURL(source: ref.source, slug: encoded, ext: ext)].compactMap { $0 }
            }
        }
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

    private static func catalogueRef(_ url: String) -> (source: String, slug: String, ext: String)? {
        for source in sources {
            let base = cdnBase[source]! + "/"
            guard url.hasPrefix(base) else { continue }
            let rest = String(url.dropFirst(base.count))
            let svgOnly = source == "simple" || source == "lobe"
            let pattern = svgOnly ? #"^([^/?#]+)\.(svg)$"# : #"^(svg|png)/([^/?#]+)\.\1$"#
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)),
                  let first = Range(match.range(at: 1), in: rest),
                  let second = Range(match.range(at: 2), in: rest)
            else { return nil }
            return svgOnly ? (source, String(rest[first]), String(rest[second])) : (source, String(rest[second]), String(rest[first]))
        }
        return nil
    }
}
