import Foundation

/// Shows the app in the language chosen in Stackyard's settings, not the
/// iPhone's. Text views follow the locale in the environment. Strings built in
/// code look up through `String(localized:)` below.
nonisolated enum AppLanguage {
    nonisolated(unsafe) private(set) static var bundle = Bundle.main
    nonisolated(unsafe) private(set) static var code = "en"
    nonisolated(unsafe) private(set) static var locale = Locale(identifier: "en")
    /// The iPhone's separators with the chosen language's digits, as the web does.
    nonisolated(unsafe) private(set) static var numberLocale = Locale.current

    static var isRightToLeft: Bool { code == "fa" }

    static func apply(_ code: String) {
        self.code = code
        locale = Locale(identifier: code)
        var parts = Locale.Components(locale: .current)
        parts.numberingSystem = locale.numberingSystem
        numberLocale = Locale(components: parts)
        bundle = Bundle.main.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
    }
}

extension String {
    /// Foundation's lookup follows the iPhone's language. Keep every call on this one.
    nonisolated init(localized key: String.LocalizationValue, comment: StaticString? = nil) {
        self.init(localized: key, table: nil, bundle: AppLanguage.bundle, locale: AppLanguage.locale, comment: comment)
    }
}
