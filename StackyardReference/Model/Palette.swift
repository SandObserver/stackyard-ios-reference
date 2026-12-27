import SwiftUI

/// Stackyard's named colours, as in palette.js. Tiles, badges and widgets
/// store these names instead of hex values.
nonisolated enum Palette {
    private static let hues: [String: (dark: String, light: String)] = [
        "red": ("#FF4245", "#FF383C"), "orange": ("#FF9230", "#FF8D28"), "yellow": ("#FFD600", "#FFCC00"),
        "green": ("#30D158", "#34C759"), "mint": ("#00DAC3", "#00C8B3"), "teal": ("#00D2E0", "#00C3D0"),
        "cyan": ("#3CD3FE", "#00C0E8"), "blue": ("#0091FF", "#0088FF"), "indigo": ("#6D7CFF", "#6155F5"),
        "purple": ("#DB34F2", "#CB30E0"), "pink": ("#FF375F", "#FF2D55"), "brown": ("#B78A66", "#AC7F5E"),
        "gray": ("#8E8E93", "#8E8E93"),
        "accent": ("#00D2E0", "#0071A4"), "success": ("#30D158", "#238539"), "warning": ("#FF9230", "#C93400"),
        "danger": ("#FF4245", "#D70015"), "info": ("#0091FF", "#0040DD"),
    ]

    /// The hex value of a named colour, or nil for a hex or unknown name.
    static func hex(_ name: String, dark: Bool) -> String? {
        hues[name].map { dark ? $0.dark : $0.light }
    }

    @MainActor static func color(_ name: String, dark: Bool) -> Color? {
        systemColor(name).map { Color(uiColor: $0) } ?? (hex(name, dark: dark) ?? name).flatMap { Color(hex: $0) }
    }

    @MainActor static func systemColor(_ name: String) -> UIColor? {
        switch name {
        case "red": .systemRed
        case "orange": .systemOrange
        case "yellow": .systemYellow
        case "green": .systemGreen
        case "mint": .systemMint
        case "teal": .systemTeal
        case "cyan": .systemCyan
        case "blue": .systemBlue
        case "indigo": .systemIndigo
        case "purple": .systemPurple
        case "pink": .systemPink
        case "brown": .systemBrown
        case "gray": .systemGray
        default: nil
        }
    }

    @MainActor static func resolvedHex(_ name: String, dark: Bool, increasedContrast: Bool) -> String? {
        guard let system = systemColor(name) else { return hex(name, dark: dark) }
        let traits = UITraitCollection { traits in
            traits.userInterfaceStyle = dark ? .dark : .light
            traits.accessibilityContrast = increasedContrast ? .high : .normal
        }
        return Color(uiColor: system.resolvedColor(with: traits)).hexString
    }

    static func title(_ name: String) -> String {
        switch name {
        case "light": String(localized: "White")
        case "danger": String(localized: "Danger")
        case "info": String(localized: "Info")
        case "success": String(localized: "Success")
        case "warning": String(localized: "Warning")
        case "accent": String(localized: "Accent")
        case "red": String(localized: "Red")
        case "orange": String(localized: "Orange")
        case "yellow": String(localized: "Yellow")
        case "green": String(localized: "Green")
        case "mint": String(localized: "Mint")
        case "teal": String(localized: "Teal")
        case "cyan": String(localized: "Cyan")
        case "blue": String(localized: "Blue")
        case "indigo": String(localized: "Indigo")
        case "purple": String(localized: "Purple")
        case "pink": String(localized: "Pink")
        case "brown": String(localized: "Brown")
        case "gray": String(localized: "Gray")
        default: name.prefix(1).uppercased() + name.dropFirst()
        }
    }
}
