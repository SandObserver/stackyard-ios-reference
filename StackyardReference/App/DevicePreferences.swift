import SwiftUI

/// Settings kept on this device only, like the ones Stackyard keeps in the
/// browser. UI tests set them with launch arguments such as `-rightToLeft YES`.
enum PrefKey {
    static let displayMode = "displayMode"
    static let iconStyle = "iconStyle"
    static let glass = "glass"
    static let reduceTransparency = "reduceTransparency"
    static let rightToLeft = "rightToLeft"
    static let demoWidgetData = "demoWidgetData"
}

extension UserDefaults {
    /// True only when the app is launched with `-rightToLeft YES`.
    var forcesRightToLeft: Bool {
        removeObject(forKey: PrefKey.rightToLeft)
        return bool(forKey: PrefKey.rightToLeft)
    }
}

enum DisplayMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: String(localized: "System Default")
        case .light: String(localized: "Light")
        case .dark: String(localized: "Dark")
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
    var title: String { self == .standard ? String(localized: "Default") : String(localized: "Clear") }
}

struct Language: Identifiable {
    let code: String
    var id: String { code }

    /// The language's name in that language, as Stackyard lists it.
    var name: String {
        let locale = Locale(identifier: code)
        return locale.localizedString(forIdentifier: code)?.capitalized(with: locale) ?? code
    }

    /// The name tagged with its own language, so VoiceOver reads it in that language.
    var spokenName: AttributedString {
        var text = AttributedString(name)
        text.languageIdentifier = code
        text[SpeechLanguageAttribute.self] = code
        return text
    }

    static let all = ["en", "de", "es", "fr", "fa", "zh-Hans"].map(Language.init)
}

/// UIKit's speech language key, which VoiceOver reads from attributed text.
nonisolated enum SpeechLanguageAttribute: AttributedStringKey {
    typealias Value = String
    static let name = NSAttributedString.Key.accessibilitySpeechLanguage.rawValue
}

/// Text and control colours that reach WCAG 4.5:1 on every row and grouped
/// background, in Light and Dark. Accent and strong accent are the web's
/// --accent and --accent-strong.
extension Color {
    static let accent = Color(UIColor { traits in
        let strong = traits.accessibilityContrast == .high
        if traits.userInterfaceStyle == .dark { return UIColor(rgb: strong ? 0x3BDDEC : 0x00D2E0) }
        return UIColor(rgb: strong ? 0x00587E : 0x0071A4)
    })
    /// Label ink on an accent fill. White on the dark-mode accent is 1.86:1.
    static let onAccent = dynamic(light: 0xFFFFFF, dark: 0x000000)
    static let accentStrong = dynamic(light: 0x00587E, dark: 0x3BDDEC)
    static let success = dynamic(light: 0x227F37, dark: 0x30D158)
    static let accessibleRed = dynamic(light: 0xD70015, dark: 0xFF4245)
    static let switchOn = dynamic(light: 0x238539, dark: 0x30D158)
    static let accessibleSecondary = dynamic(light: 0x6C6C70, dark: 0xA3A3A8)

    /// Swipe action fills. A white icon on each reaches 3:1.
    static let swipeRed = dynamic(light: 0xFF383C, dark: 0xFF4245)
    static let swipeBlue = dynamic(light: 0x0088FF, dark: 0x0091FF)
    static let swipeOrange = dynamic(light: 0xE57500, dark: 0xE27700)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traits in
            UIColor(rgb: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}
