import Foundation

/// Widget text from the web dashboard's own widget catalogues, looked up by
/// the same keys. Counted messages pick the CLDR plural form.
nonisolated enum WidgetText {
    nonisolated(unsafe) private static var catalogs: [String: [String: [String: String]]] = [:]

    static func t(_ widget: String, _ key: String, _ vars: [String: Any] = [:]) -> String {
        let lang = AppLanguage.code
        var text: String?
        if let count = vars["count"] as? Int {
            for map in [table(lang, widget), table("en", widget)] {
                text = map[key + "_" + category(count, lang)] ?? map[key + "_other"]
                if text != nil { break }
            }
        }
        text = text ?? table(lang, widget)[key] ?? table("en", widget)[key]
        var result = text ?? key
        for (name, value) in vars {
            let shown: String = switch value {
            case let n as Int: number(n)
            case let n as Double: number(n)
            default: "\(value)"
            }
            result = result.replacingOccurrences(of: "{\(name)}", with: shown)
        }
        return result
    }

    static func number(_ value: Int) -> String { value.formatted(.number.locale(AppLanguage.numberLocale)) }
    static func number(_ value: Double) -> String { value.formatted(.number.locale(AppLanguage.numberLocale)) }

    /// CLDR integer plural categories for the six languages. French and Persian
    /// put zero in "one". Never choose on count == 1.
    static func category(_ n: Int, _ lang: String) -> String {
        switch lang {
        case "zh-Hans": "other"
        case "fa": n == 0 || n == 1 ? "one" : "other"
        case "fr": n == 0 || n == 1 ? "one" : n % 1_000_000 == 0 ? "many" : "other"
        case "es": n == 1 ? "one" : n != 0 && n % 1_000_000 == 0 ? "many" : "other"
        default: n == 1 ? "one" : "other"
        }
    }

    private static func table(_ lang: String, _ widget: String) -> [String: String] {
        if catalogs[lang] == nil {
            let url = Bundle.main.url(forResource: "WidgetText-\(lang)", withExtension: "json")
            let data = url.flatMap { try? Data(contentsOf: $0) }
            catalogs[lang] = data.flatMap { try? JSONDecoder().decode([String: [String: String]].self, from: $0) } ?? [:]
        }
        return catalogs[lang]?[widget] ?? [:]
    }
}
