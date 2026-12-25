import SwiftUI

/// The tile beside a dashboard row: the item's colour with its first letter,
/// or a symbol for widgets and folders. Decorative; the row's text names it.
struct ItemIcon: View {
    let item: Item
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 30

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
            .fill(background)
            .frame(width: size, height: size)
            .overlay {
                glyph
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(foreground)
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder private var glyph: some View {
        switch item.kind {
        case .folder:
            Image(systemName: "folder.fill")
        case .widget:
            Image(systemName: Self.widgetSymbol(item.widgetType))
        case .app:
            if item.isSystem {
                Image(systemName: "gearshape.fill")
            } else {
                Text(item.label.prefix(1).uppercased())
            }
        }
    }

    private var background: Color {
        if item.kind != .app || item.isSystem { return Color(.systemGray) }
        switch item.color {
        case "dark": return .black
        case "light": return .white
        case let hex?: return Color(hex: hex) ?? Color(.systemGray5)
        case nil: return Color(.systemGray5)
        }
    }

    private var foreground: Color {
        switch item.color {
        case "light": return .black
        case nil where item.kind == .app && !item.isSystem: return .accentColor
        default: return .white
        }
    }

    static func widgetSymbol(_ type: String?) -> String {
        switch type {
        case "clock": "clock"
        case "weather": "cloud.sun"
        case "nowplaying": "music.note"
        case "system-summary": "cpu"
        case "dns": "shield.lefthalf.filled"
        case "dashboard-switch": "rectangle.2.swap"
        default: "square.text.square"
        }
    }

    static func widgetTitle(_ type: String?) -> String {
        switch type {
        case "clock": "Clock"
        case "weather": "Weather"
        case "nowplaying": "Now Playing"
        case "system-summary": "System Summary"
        case "dns": "DNS"
        case "dashboard-switch": "Dashboard Switch"
        case let other?: other.capitalized
        case nil: "Widget"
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

    /// Writes `#RRGGBB` in sRGB.
    var hexString: String {
        let resolved = UIColor(self)
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        func byte(_ channel: CGFloat) -> Int { Int((min(max(channel, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
    }
}
