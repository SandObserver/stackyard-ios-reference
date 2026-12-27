import SwiftUI

/// The tile beside a dashboard row: the item's colour with its first letter,
/// or a symbol for widgets and folders. Decorative; the row's text names it.
struct ItemIcon: View {
    let item: Item
    var fixedSide: CGFloat?
    var cornerRatio: CGFloat = 0.225
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 30
    @Environment(\.iconLoader) private var loader
    @Environment(\.colorScheme) private var colorScheme
    @State private var image: UIImage?

    private var side: CGFloat { fixedSide ?? min(size, 48) }

    var body: some View {
        RoundedRectangle(cornerRadius: side * cornerRatio, style: .continuous)
            .fill(background)
            .frame(width: side, height: side)
            .overlay {
                if let image, item.kind == .app {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: side * 0.64, height: side * 0.64)
                } else {
                    glyph
                        .font(.system(size: side * 0.5, weight: .semibold))
                        .foregroundStyle(foreground)
                }
            }
            .task(id: TaskKey(raw: item.iconUrl, loader: loader.map(ObjectIdentifier.init))) {
                guard let loader, let raw = item.iconUrl, item.kind == .app, !item.isSystem else {
                    image = nil
                    return
                }
                image = await loader.image(for: raw)
            }
            .accessibilityHidden(true)
    }

    private struct TaskKey: Equatable {
        let raw: String?
        let loader: ObjectIdentifier?
    }

    @ViewBuilder private var glyph: some View {
        switch item.kind {
        case .folder:
            tileIcon("folder")
        case .widget:
            tileIcon(Self.widgetSymbol(item.widgetType))
        case .app:
            if item.isSystem {
                tileIcon("general")
            } else {
                Text(item.label.prefix(1).uppercased())
            }
        }
    }

    private func tileIcon(_ name: String) -> some View {
        Image("sy-\(name)")
            .resizable()
            .scaledToFit()
            .frame(width: side * 0.6, height: side * 0.6)
    }

    /// The tile's fill as a hex value, for the named styles and palette colours.
    private var fillHex: String? {
        switch item.color {
        case "dark": "#1C1C1E"
        case "light": "#F2F2F7"
        case let name?: Palette.hex(name, dark: colorScheme == .dark) ?? name
        case nil: nil
        }
    }

    private var background: Color {
        if item.kind != .app || item.isSystem { return Color(.systemGray) }
        if item.color == "clear" { return Color(.systemGray).opacity(0.36) }
        return fillHex.flatMap { Color(hex: $0) } ?? Color(.systemGray5)
    }

    private var foreground: Color {
        guard item.kind == .app, !item.isSystem else { return .white }
        if item.color == nil { return .accentColor }
        if item.color == "clear" { return .primary }
        return fillHex.flatMap { Color(hex: $0) != nil ? Color.inkWithMostContrast(onHex: $0) : nil } ?? .white
    }

    static func widgetSymbol(_ type: String?) -> String {
        switch type {
        case "system-summary": "system"
        case "dashboard-switch": "switcher"
        case "disk-health": "disk"
        case "backup", "books", "clock", "connections", "dns", "downloads", "github", "nowplaying", "upnext", "weather":
            type ?? "widget"
        default: "widget"
        }
    }

    static func widgetTitle(_ type: String?) -> String {
        switch type {
        case "clock": "Clock"
        case "weather": "Weather"
        case "nowplaying": "Now Playing"
        case "system-summary": String(localized: "System Summary")
        case "dns": "DNS"
        case "dashboard-switch": String(localized: "Dashboard Switch")
        case let other?: other.capitalized
        case nil: String(localized: "Widget")
        }
    }
}

extension Color {
    /// Reads `#RRGGBB`.
    init?(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    /// Black or white, whichever has the higher WCAG contrast on `#RRGGBB`.
    static func inkWithMostContrast(onHex hex: String) -> Color {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return .white }
        func linear(_ shift: UInt32) -> Double {
            let channel = Double((value >> shift) & 0xFF) / 255
            return channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
        let onWhite = 1.05 / (luminance + 0.05)
        let onBlack = (luminance + 0.05) / 0.05
        return onWhite >= onBlack ? .white : .black
    }

    /// Writes `#RRGGBB` in sRGB.
    var hexString: String {
        let resolved = UIColor(self)
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        func byte(_ channel: CGFloat) -> Int { Int((min(max(channel, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
    }
}
