import SwiftUI
import UIKit

/// The home screen wallpaper. The demo shows the bundled image; a server
/// dashboard follows the web's backgroundFor and defaultBackground.
struct HomeWallpaper: View {
    let size: CGSize
    @Environment(ConfigStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    private static let backdrop = Color(red: 13 / 255, green: 17 / 255, blue: 23 / 255)

    private var background: [String: JSONValue] {
        store.config.settings.raw["background"]?.objectValue ?? [:]
    }

    private var type: String { background["type"]?.stringValue ?? "" }
    private var url: String { background["url"]?.stringValue ?? "" }
    private var usesDefault: Bool { type.isEmpty || (type == "url" && url.isEmpty) }
    private var brightness: Double {
        if usesDefault { return 1 }
        let value = background["brightness"]?.doubleValue ?? 0.62
        return value.isFinite ? value : 0.62
    }

    /// The web's --bg-base, shown when the settings name no wallpaper.
    private var baseColor: Color {
        colorScheme == .dark ? Color(red: 13 / 255, green: 17 / 255, blue: 23 / 255) : Color(red: 229 / 255, green: 229 / 255, blue: 234 / 255)
    }

    var body: some View {
        Group {
            if store.client == nil {
                Image("Wallpaper")
                    .resizable()
                    .scaledToFill()
            } else if type == "color" {
                if let hex = background["color"]?.stringValue, !hex.isEmpty {
                    Color(hex: hex) ?? Self.backdrop
                } else {
                    baseColor
                }
            } else {
                ZStack {
                    usesDefault
                        ? (colorScheme == .dark ? Color(red: 14 / 255, green: 31 / 255, blue: 43 / 255) : Color(red: 246 / 255, green: 238 / 255, blue: 223 / 255))
                        : Self.backdrop
                    if let image = image ?? store.client?.cache.wallpaper(cacheKey) {
                        if type == "url", background["fit"]?.stringValue == "fit" {
                            Image(uiImage: image).resizable().scaledToFit()
                        } else {
                            Image(uiImage: image).resizable().scaledToFill()
                        }
                    }
                }
                .brightness(brightness - 1)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .accessibilityHidden(true)
        .task(id: Key(type: type, url: url, pick: store.config.settings.raw["wallpaperPick"]?.stringValue, saved: store.savedWallpaper, dark: colorScheme == .dark, client: store.client.map(ObjectIdentifier.init))) {
            await load()
        }
    }

    private var cacheKey: String {
        [type, url, store.config.settings.raw["wallpaperPick"]?.stringValue ?? "", colorScheme == .dark ? "dark" : "light"].joined(separator: "|")
    }

    private struct Key: Equatable {
        let type: String
        let url: String
        let pick: String?
        let saved: ConfigStore.SavedWallpaper?
        let dark: Bool
        let client: ObjectIdentifier?
    }

    private func load() async {
        guard let client = store.client, type != "color" else {
            image = nil
            store.todaysPhoto = nil
            return
        }
        if type != "unsplash" { store.todaysPhoto = nil }
        var target: URL?
        if usesDefault {
            target = client.url("/default-wallpaper-phone-\(colorScheme == .dark ? "dark" : "light").avif")
        } else if type == "url" {
            target = URL(string: url, relativeTo: client.baseURL)?.absoluteURL
        } else if type == "unsplash" {
            guard store.savedWallpaper?.type == "unsplash" else { return }
            let photo = await client.todaysPhoto()
            guard !Task.isCancelled else { return }
            store.todaysPhoto = photo
            if let text = photo?.url?.absoluteString {
                target = sized(text)
            } else {
                target = client.url("/default-wallpaper-phone-\(colorScheme == .dark ? "dark" : "light").avif")
            }
        }
        guard let target, let data = await client.data(at: target) else { return }
        let key = cacheKey
        guard let decoded = await ImageDecoding.image(data, longSide: max(size.width, size.height) * displayScale),
              !Task.isCancelled else { return }
        image = decoded
        client.cache.saveWallpaper(decoded, key: key)
    }

    /// Asks Unsplash for the screen's size, like the web's wallpaper cache.
    private func sized(_ text: String) -> URL? {
        guard var parts = URLComponents(string: text) else { return nil }
        guard parts.host == "images.unsplash.com" else { return parts.url }
        let scale = displayScale
        var w = size.width * scale, h = size.height * scale
        let long = max(w, h)
        if long > 2880 { w = w * 2880 / long; h = h * 2880 / long }
        var items = (parts.queryItems ?? []).filter { !["w", "h", "q", "auto", "fm"].contains($0.name) }
        items += [
            URLQueryItem(name: "w", value: String(Int(w.rounded()))),
            URLQueryItem(name: "h", value: String(Int(h.rounded()))),
            URLQueryItem(name: "q", value: "75"),
            URLQueryItem(name: "auto", value: "format"),
        ]
        parts.queryItems = items
        return parts.url
    }
}
