import Foundation

/// The Live Activity form of one app, read from and written back to the
/// stored `monitoring.activity` block the way the web editor does.
nonisolated struct LiveActivity: Equatable, Sendable {
    static let pollMin = 10
    static let pollMax = 3600
    static let maxLabels = 5
    static let defaultColor = "info"

    /// A query parameter or header. A stored secret comes back blank with `valueSet`.
    struct Row: Equatable, Identifiable, Sendable {
        let id = UUID()
        var key = ""
        var value = ""
        var secret = false
        var valueSet = false

        static func == (a: Row, b: Row) -> Bool {
            a.key == b.key && a.value == b.value && a.secret == b.secret && a.valueSet == b.valueSet
        }
    }

    struct Label: Equatable, Identifiable, Sendable {
        let id = UUID()
        var path: String
        var name = ""
        var unit = ""
        var color = LiveActivity.defaultColor
        var min = ""

        static func == (a: Label, b: Label) -> Bool {
            a.path == b.path && a.name == b.name && a.unit == b.unit && a.color == b.color && a.min == b.min
        }
    }

    var enabled = false
    var url = ""
    var interval = "30"
    var authOn = false
    var username = ""
    var password = ""
    var passwordSet = false
    var params: [Row] = []
    var headers: [Row] = []
    var labels: [Label] = []
    var combine = false

    init() {}

    init(_ item: Item) {
        let act = item.raw[path: ["monitoring", "activity"]]?.objectValue ?? [:]
        enabled = act["enabled"]?.boolValue == true
        url = act["url"]?.stringValue ?? ""
        if let n = act["interval"]?.doubleValue { interval = String(Int(n)) }
        params = Self.rows(act["params"])
        headers = Self.rows(act["headers"])
        if let login = act["login"]?.objectValue {
            username = login["username"]?.stringValue ?? ""
            passwordSet = login["passwordSet"]?.boolValue == true
        }
        authOn = !params.isEmpty || !headers.isEmpty || !username.isEmpty
        if let stored = act["labels"]?.arrayValue, !stored.isEmpty {
            labels = stored.compactMap { value in
                guard let l = value.objectValue, let path = l["path"]?.stringValue, !path.isEmpty else { return nil }
                return Label(
                    path: path, name: l["name"]?.stringValue ?? "", unit: l["unit"]?.stringValue ?? "",
                    color: l["color"]?.stringValue ?? Self.defaultColor,
                    min: l["min"]?.doubleValue.map { String(Int($0)) } ?? ""
                )
            }
        } else if let extract = act["extract"] {
            let list = extract.arrayValue ?? [extract]
            labels = list.compactMap { $0.stringValue ?? $0.objectValue?["path"]?.stringValue }.filter { !$0.isEmpty }.map { Label(path: $0) }
        }
        combine = act["combine"]?.boolValue == true || (act["labels"] == nil && labels.count >= 2)
        if let custom = act["custom"]?.objectValue, !labels.isEmpty, act["labels"] == nil || combine {
            labels[0].unit = custom["unit"]?.stringValue ?? ""
            labels[0].color = custom["color"]?.stringValue ?? Self.defaultColor
            labels[0].min = custom["min"]?.doubleValue.map { String(Int($0)) } ?? ""
        }
    }

    private static func rows(_ value: JSONValue?) -> [Row] {
        if let list = value?.arrayValue {
            return list.compactMap(\.objectValue).map {
                Row(key: $0["key"]?.stringValue ?? "", value: $0["value"]?.stringValue ?? "",
                    secret: $0["secret"]?.boolValue == true, valueSet: $0["valueSet"]?.boolValue == true)
            }
        }
        if let map = value?.objectValue {
            return map.sorted { $0.key < $1.key }.map { Row(key: $0.key, value: $0.value.stringValue ?? "") }
        }
        return []
    }

    /// Whole seconds in range, or nil.
    var pollSeconds: Int? {
        guard let n = Int(interval.trimmingCharacters(in: .whitespaces)), (Self.pollMin...Self.pollMax).contains(n) else { return nil }
        return n
    }

    /// A login typed into the URL is never sent.
    var urlHasLogin: Bool { URLComponents(string: url)?.user != nil }

    func jsonRows(_ rows: [Row]) -> JSONValue? {
        let out: [JSONValue] = rows.compactMap { r in
            let key = r.key.trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { return nil }
            var o: [String: JSONValue] = ["key": .string(key), "secret": .bool(r.secret)]
            if !r.value.isEmpty { o["value"] = .string(r.value) } else if r.valueSet { o["valueSet"] = .bool(true) } else { o["value"] = .string("") }
            return .object(o)
        }
        return out.isEmpty ? nil : .array(out)
    }

    /// The `params`, `headers` and `login` sent to the server. Nothing with Authentication off.
    var auth: (params: JSONValue?, headers: JSONValue?, login: JSONValue?) {
        guard authOn else { return (nil, nil, nil) }
        let user = username.trimmingCharacters(in: .whitespaces)
        var login: JSONValue?
        if !user.isEmpty {
            var o: [String: JSONValue] = ["username": .string(user)]
            if !password.isEmpty { o["password"] = .string(password) }
            login = .object(o)
        }
        return (jsonRows(params), jsonRows(headers), login)
    }

    private static func labelJSON(_ l: Label, path: String) -> [String: JSONValue] {
        var o: [String: JSONValue] = [:]
        if !path.isEmpty { o["path"] = .string(path) }
        let name = l.name.trimmingCharacters(in: .whitespaces), unit = l.unit.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { o["name"] = .string(name) }
        if !unit.isEmpty { o["unit"] = .string(unit) }
        if l.color != defaultColor { o["color"] = .string(l.color) }
        if let min = Double(l.min.trimmingCharacters(in: .whitespaces)).map({ $0.rounded(.down) }), min > 1 { o["min"] = .number(min) }
        return o
    }

    /// Writes the block as buildAppItem does. Keys the form does not edit are kept.
    func write(into item: inout Item) {
        var act = item.raw[path: ["monitoring", "activity"]]?.objectValue ?? [:]
        let paths = labels.map(\.path)
        let together = paths.count >= 2 && combine
        act["enabled"] = .bool(enabled && !url.trimmingCharacters(in: .whitespaces).isEmpty)
        act["url"] = url.isEmpty ? nil : .string(url.trimmingCharacters(in: .whitespaces))
        let a = auth
        act["params"] = a.params
        act["headers"] = a.headers
        act["login"] = a.login
        act["extract"] = paths.count == 1 ? .string(paths[0]) : paths.count > 1 ? .array(paths.map { .object(["path": .string($0)]) }) : nil
        act["labels"] = together || labels.isEmpty ? nil : .array(labels.prefix(Self.maxLabels).map { .object(Self.labelJSON($0, path: $0.path)) })
        act["combine"] = together ? .bool(true) : nil
        let kept = Int(interval.trimmingCharacters(in: .whitespaces)).map { min(Self.pollMax, max(Self.pollMin, $0)) } ?? 30
        act["interval"] = .number(Double(enabled ? (pollSeconds ?? kept) : kept))
        if together, let first = labels.first {
            var custom = Self.labelJSON(first, path: "")
            custom.removeValue(forKey: "name")
            act["custom"] = custom.isEmpty ? nil : .object(custom)
        } else {
            act["custom"] = nil
        }
        item.raw[path: ["monitoring", "activity"]] = act.isEmpty ? nil : .object(act)
    }
}
