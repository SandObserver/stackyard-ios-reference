import Foundation

/// A widget type as `/api/widgets` describes it. Labels arrive translated.
nonisolated struct WidgetManifest: Decodable, Sendable, Identifiable, Hashable {
    struct ViewInfo: Decodable, Sendable, Hashable {
        let sizes: [String]?
    }

    let name: String
    let label: String
    let description: String?
    let sizes: [String]
    let fields: [WidgetField]
    let views: [String: ViewInfo]?
    let viewField: String?
    let defaultView: String?

    var id: String { name }

    /// The sizes the chosen view allows, as sizesForView does.
    func sizes(for values: [String: JSONValue]) -> [String] {
        guard let views, let viewField else { return sizes }
        let view = values[viewField]?.stringValue ?? defaultView ?? ""
        guard let allowed = views[view]?.sizes, !allowed.isEmpty else { return sizes }
        let narrowed = sizes.filter(allowed.contains)
        return narrowed.isEmpty ? sizes : narrowed
    }
}

nonisolated struct WidgetField: Decodable, Sendable, Hashable, Identifiable {
    struct Option: Decodable, Sendable, Hashable {
        let value: JSONValue
        let label: String?
        let hint: String?
        let set: [String: JSONValue]?

        var key: String { value.text }
        var title: String { label ?? value.text }
    }

    struct ShowIf: Decodable, Sendable, Hashable {
        let field: String
        let equals: JSONValue?
        let `in`: [JSONValue]?
    }

    let key: String
    let type: String
    let label: String?
    let placeholder: String?
    let hint: String?
    let optional: Bool?
    let transient: Bool?
    let `default`: JSONValue?
    let options: [Option]?
    let optionsFrom: String?
    let variant: String?
    let showIf: ShowIf?
    let fields: [WidgetField]?
    let min: Int?
    let max: Int?
    let count: Int?
    let countBySize: [String: Int]?
    let maxBySize: [String: Int]?
    let searches: String?
    let carries: [String]?
    let rowLabel: String?

    var id: String { key + type + (showIf.map { "\($0.field)=\($0.equals?.text ?? "")" } ?? "") }
    var title: String { label ?? key }
    var isOptional: Bool { optional == true || transient == true }
    var isPills: Bool { type == "select" && variant == "pills" }
    var isSection: Bool { ["group", "object", "picklist"].contains(type) }

    /// The value a control shows when the config holds none.
    func effective(_ values: [String: JSONValue]) -> JSONValue? {
        if let stored = values[key] { return stored }
        switch type {
        case "toggle": return .bool(`default`?.boolValue ?? false)
        case "color": return `default` ?? .string("#0091FF")
        case "multiselect": return `default` ?? .array([])
        case "select" where isPills: return `default` ?? options?.first?.value
        default: return `default`
        }
    }

    /// Rows a group starts with and may grow to, as groupBounds does.
    func bounds(size: String) -> (min: Int, max: Int) {
        if let fixed = countBySize?[size] { return (fixed, fixed) }
        return (min ?? 0, maxBySize?[size] ?? max ?? 99)
    }

    func pickCount(size: String) -> Int { countBySize?[size] ?? count ?? 1 }
}

nonisolated extension JSONValue {
    /// The value as JavaScript's String() writes it, for showIf comparisons.
    var text: String {
        switch self {
        case .string(let s): s
        case .bool(let b): b ? "true" : "false"
        case .number(let n): n.rounded() == n && abs(n) < 1e15 ? String(Int(n)) : String(n)
        case .null: "null"
        case .array(let a): a.map(\.text).joined(separator: ",")
        case .object: "[object Object]"
        }
    }
}

/// The web form's rules for showing, checking and saving manifest fields.
nonisolated enum WidgetForm {
    static func matches(_ cond: WidgetField.ShowIf, _ current: JSONValue?) -> Bool {
        if let list = cond.in { return list.map(\.text).contains(current?.text ?? "undefined") }
        if case .bool(let b)? = current { return b == (cond.equals.map(truthy) ?? false) }
        return (current?.text ?? "undefined") == (cond.equals?.text ?? "undefined")
    }

    private static func truthy(_ v: JSONValue) -> Bool {
        switch v {
        case .bool(let b): b
        case .number(let n): n != 0
        case .string(let s): !s.isEmpty
        case .null: false
        default: true
        }
    }

    /// Which fields show, following showIf chains by position.
    static func visible(_ fields: [WidgetField], _ values: [String: JSONValue]) -> [Bool] {
        var byKey: [String: [Int]] = [:]
        for (i, f) in fields.enumerated() { byKey[f.key, default: []].append(i) }
        var memo: [Int: Bool] = [:]
        func live(_ key: String) -> JSONValue? {
            fields.first { $0.key == key }?.effective(values) ?? values[key]
        }
        func shown(_ i: Int) -> Bool {
            if let known = memo[i] { return known }
            memo[i] = false
            var ok = true
            if let cond = fields[i].showIf {
                let deps = byKey[cond.field]
                ok = (deps.map { $0.contains(where: shown) } ?? true) && matches(cond, live(cond.field))
            }
            memo[i] = ok
            return ok
        }
        return fields.indices.map(shown)
    }

    /// The saved config, as collectFieldValues builds it.
    static func collect(_ fields: [WidgetField], _ values: [String: JSONValue], size: String, includeTransient: Bool = false) -> [String: JSONValue] {
        var out: [String: JSONValue] = [:]
        let shown = visible(fields, values)
        for (i, f) in fields.enumerated() where shown[i] {
            if f.transient == true, !includeTransient { continue }
            switch f.type {
            case "text", "number":
                guard let v = values[f.key] ?? f.default else { continue }
                let typed = v.text.trimmingCharacters(in: .whitespaces)
                guard !typed.isEmpty else { continue }
                if f.type == "number" {
                    if let n = Double(typed) { out[f.key] = .number(n) }
                } else {
                    out[f.key] = .string(typed)
                }
            case "secret":
                let typed = values[f.key]?.stringValue?.trimmingCharacters(in: .whitespaces) ?? ""
                if !typed.isEmpty { out[f.key] = .string(typed) }
            case "select" where !f.isPills:
                out[f.key] = .string(values[f.key]?.text ?? f.default?.text ?? "")
                for key in f.carries ?? [] where values[key] != nil { out[key] = values[key] }
            case "picklist":
                let n = f.pickCount(size: size)
                var list = values[f.key]?.arrayValue ?? []
                list = Array(list.prefix(n))
                while list.count < n { list.append(.null) }
                out[f.key] = .array(list.map { $0.text.isEmpty ? .null : $0 })
            case "object":
                let inner = values[f.key]?.objectValue ?? [:]
                out[f.key] = .object(collect(simple(f.fields), inner, size: size, includeTransient: includeTransient))
            case "group":
                let sub = simple(f.fields)
                let secrets = sub.filter { $0.type == "secret" }.map(\.key)
                let rows = values[f.key]?.arrayValue?.compactMap(\.objectValue) ?? []
                out[f.key] = .array(rows.map { row in
                    var built = collect(sub, row, size: size, includeTransient: includeTransient)
                    for k in secrets where built[k] == nil && row[k + "Set"]?.boolValue == true { built[k + "Set"] = .bool(true) }
                    if !secrets.isEmpty { built["savedRow"] = row["savedRow"] ?? .null }
                    return .object(built)
                })
            default:
                if let v = f.effective(values) { out[f.key] = v }
            }
        }
        return out
    }

    /// Group and object rows hold only plain fields.
    static func simple(_ fields: [WidgetField]?) -> [WidgetField] {
        (fields ?? []).filter { $0.type != "group" && $0.type != "object" }
    }

    /// The first visible required field left blank, as the web's validate() finds it.
    static func missing(_ fields: [WidgetField], _ values: [String: JSONValue], size: String, suffix: String = "") -> String? {
        let shown = visible(fields, values)
        for (i, f) in fields.enumerated() where shown[i] && f.searches == nil {
            switch f.type {
            case "group":
                let rows = values[f.key]?.arrayValue?.compactMap(\.objectValue) ?? []
                for (n, row) in rows.enumerated() {
                    if let name = missing(simple(f.fields), row, size: size, suffix: " (\(f.title) \(n + 1))") { return name }
                }
            case "object":
                if let name = missing(simple(f.fields), values[f.key]?.objectValue ?? [:], size: size) { return name }
            case "secret":
                guard !f.isOptional else { continue }
                let typed = values[f.key]?.stringValue?.trimmingCharacters(in: .whitespaces) ?? ""
                if typed.isEmpty, values[f.key + "Set"]?.boolValue != true { return f.title + suffix }
            case "toggle", "color":
                continue
            default:
                guard !f.isOptional else { continue }
                let v = f.type == "text" || f.type == "number" ? (values[f.key] ?? f.default) : f.effective(values)
                if v == nil || v == .null || v?.text.trimmingCharacters(in: .whitespaces).isEmpty == true { return f.title + suffix }
            }
        }
        return nil
    }

    /// A group's rows padded or cut to its bounds, each tagged with its saved index.
    static func seededRows(_ f: WidgetField, _ value: JSONValue?, size: String) -> [JSONValue] {
        let (lo, hi) = f.bounds(size: size)
        let tracked = simple(f.fields).contains { $0.type == "secret" }
        var rows: [JSONValue] = (value?.arrayValue ?? []).enumerated().map { i, row in
            var o = row.objectValue ?? [:]
            if tracked, o["savedRow"] == nil { o["savedRow"] = .number(Double(i)) }
            return .object(o)
        }
        while rows.count < lo { rows.append(.object(tracked ? ["savedRow": .null] : [:])) }
        if rows.count > hi { rows = Array(rows.prefix(hi)) }
        return rows
    }
}
