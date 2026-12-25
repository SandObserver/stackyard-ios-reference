import SwiftUI

/// Settings kept on this device only, like the ones Stackyard keeps in the
/// browser. UI tests set them with launch arguments such as `-rightToLeft YES`.
enum PrefKey {
    static let displayMode = "displayMode"
    static let iconStyle = "iconStyle"
    static let glass = "glass"
    static let reduceTransparency = "reduceTransparency"
    static let stackyardAccent = "stackyardAccent"
    static let rightToLeft = "rightToLeft"
}

enum DisplayMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System Default"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum IconStyle: String, CaseIterable, Identifiable {
    case standard = "default"
    case clear
    var id: String { rawValue }
    var title: String { self == .standard ? "Default" : "Clear" }
}

struct Language: Identifiable {
    let code: String
    var id: String { code }

    /// The language's name in that language, as Stackyard lists it.
    var name: String {
        let locale = Locale(identifier: code)
        return locale.localizedString(forIdentifier: code)?.capitalized(with: locale) ?? code
    }

    static let all = ["en", "de", "es", "fr", "fa", "zh-Hans"].map(Language.init)
}

extension Color {
    static let stackyardAccent = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x00 / 255, green: 0xD2 / 255, blue: 0xE0 / 255, alpha: 1)
            : UIColor(red: 0x00 / 255, green: 0x71 / 255, blue: 0xA4 / 255, alpha: 1)
    })
}
