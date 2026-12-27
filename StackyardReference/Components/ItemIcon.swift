import SwiftUI

/// The tile beside a dashboard row: the item's colour with its first letter,
/// or a symbol for widgets and folders. Decorative; the row's text names it.
struct ItemIcon: View {
    let item: Item
    var fixedSide: CGFloat?
    var cornerRatio: CGFloat = 0.225
    var finished = false
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 30
    @Environment(\.iconLoader) private var loader
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.iconOnGlass) private var onGlass
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @AppStorage(PrefKey.iconStyle) private var iconStyle = IconStyle.standard
    @AppStorage(PrefKey.reduceTransparency) private var reduceTransparency = false
    @AppStorage(PrefKey.glass) private var glass = 0.0
    @State private var image: UIImage?

    init(item: Item, fixedSide: CGFloat? = nil, cornerRatio: CGFloat = 0.225, finished: Bool = false) {
        self.item = item
        self.fixedSide = fixedSide
        self.cornerRatio = cornerRatio
        self.finished = finished
        if item.kind == .app, !item.isSystem, let raw = item.iconUrl {
            _image = State(initialValue: LaunchCache.current.withLock { $0 }?.icon(raw))
        }
    }

    private var side: CGFloat { fixedSide ?? min(size, 48) }
    private var inList: Bool { fixedSide == nil }

    private var clear: Bool {
        !inList && iconStyle == .clear && !reduceTransparency && !systemReduceTransparency && contrast != .increased
    }

    var body: some View {
        plate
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
                        .symbolRenderingMode(.monochrome)
                        .foregroundStyle(clear ? .white : foreground)
                }
            }
            .task(id: TaskKey(raw: item.iconUrl, loader: loader.map(ObjectIdentifier.init))) {
                guard let raw = item.iconUrl, item.kind == .app, !item.isSystem else {
                    image = nil
                    return
                }
                guard let loader else { return }
                image = await loader.image(for: raw)
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder private var plate: some View {
        let shape = RoundedRectangle(cornerRadius: side * cornerRatio, style: .continuous)
        if !clear {
            if finished && item.color != "clear" {
                PlateFinish(fill: background, corner: side * cornerRatio,
                            hairline: colorScheme == .light && item.color == nil && !item.isSystem)
            } else {
                shape.fill(background)
            }
        } else if onGlass {
            shape.fill(.regularMaterial.opacity(glass))
                .overlay { shape.fill(colorScheme == .dark
                ? Color(.sRGB, red: 16 / 255, green: 16 / 255, blue: 16 / 255, opacity: 0.742)
                : Color(.sRGB, red: 96 / 255, green: 96 / 255, blue: 96 / 255, opacity: 0.314)) }
        } else {
            Color.clear.homeGlass(shape)
        }
    }

    private struct TaskKey: Equatable {
        let raw: String?
        let loader: ObjectIdentifier?
    }

    @ViewBuilder private var glyph: some View {
        switch item.kind {
        case .folder:
            if inList { listSymbol("folder") } else { tileIcon("folder") }
        case .widget:
            if inList { listSymbol(Self.widgetSymbol(item.widgetType) ?? item.widgetSize.rawValue) }
            else { tileIcon(Self.widgetSymbol(item.widgetType) ?? "widget") }
        case .app:
            if item.isSystem {
                Image(clear || colorScheme == .dark ? "settings-on-dark" : "settings-on-light")
                    .resizable()
                    .scaledToFit()
                    .frame(width: side * (inList ? 0.75 : 0.78), height: side * (inList ? 0.75 : 0.78))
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

    private func listSymbol(_ name: String) -> some View {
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
        case let name?: Palette.resolvedHex(name, dark: colorScheme == .dark, increasedContrast: contrast == .increased) ?? name
        case nil: nil
        }
    }

    private var background: Color {
        if item.isSystem { return Color(hex: colorScheme == .dark ? "#1C1C1E" : "#F2F2F7") ?? Color(.systemGray) }
        if item.kind != .app { return Color(.systemGray) }
        if item.color == "clear" { return Color(.systemGray).opacity(0.36) }
        if let name = item.color, let system = Palette.systemColor(name) { return Color(uiColor: system) }
        return fillHex.flatMap { Color(hex: $0) } ?? Color(.systemGray5)
    }

    private var foreground: Color {
        guard item.kind == .app, !item.isSystem else { return .white }
        if item.color == nil { return Self.letterBlue }
        if item.color == "clear" { return .primary }
        return fillHex.flatMap { Color(hex: $0) != nil ? Color.inkWithMostContrast(onHex: $0) : nil } ?? .white
    }

    private static let letterBlue = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x5A / 255, green: 0xB0 / 255, blue: 1, alpha: 1)
            : UIColor(red: 0, green: 0x56 / 255, blue: 0xB3 / 255, alpha: 1)
    })

    static func widgetSymbol(_ type: String?) -> String? {
        switch type {
        case "system-summary": "system"
        case "dashboard-switch": "switcher"
        case "disk-health": "disk"
        case "backup", "books", "clock", "connections", "dns", "downloads", "github", "nowplaying", "upnext", "weather":
            type
        default: nil
        }
    }

    static func widgetTitle(_ type: String?) -> String {
        switch type {
        case "clock": String(localized: "Clock")
        case "weather": String(localized: "Weather")
        case "nowplaying": String(localized: "Now Playing")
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

extension EnvironmentValues {
    /// True inside the Dock, a folder icon and an open folder, which are glass already.
    @Entry var iconOnGlass = false
}
