import Foundation

nonisolated enum ForeignImport {
    struct Skipped: Sendable, Equatable {
        let name: String?
        let group: String?
        let reason: String
        let detail: String?
    }

    struct Note: Sendable, Equatable {
        let name: String?
        let group: String?
        let code: String
        let detail: String?
    }

    struct Output: Sendable {
        var items: [JSONValue] = []
        var skipped: [Skipped] = []
        var notes: [Note] = []
    }

    enum Kind: String, Sendable {
        case homepageServices = "homepage-services"
        case homepageBookmarks = "homepage-bookmarks"
        case dashy
    }

    enum SkipReason: String, Sendable {
        case noLabel = "no-label"
        case noHref = "no-href"
        case unsafeHref = "unsafe-href"
        case placeholderHref = "placeholder-href"
        case relativeHref = "relative-href"
        case unreadable
        case unparsable
        case noNameOrGroup = "no-name-or-group"
        case fileYAML = "file-yaml"
        case fileTooLarge = "file-too-large"
        case fileUnknown = "file-unknown"
    }

    enum NoteCode: String, Sendable {
        case iconDropped = "icon-dropped"
        case pingDropped = "ping-dropped"
        case containerOnRemote = "container-on-remote"
        case groupFlattened = "group-flattened"
        case subitemsFlattened = "subitems-flattened"
        case widgetAsLink = "widget-as-link"
        case widgetsDropped = "widgets-dropped"
        case localURLDropped = "local-url-dropped"
        case fieldsDropped = "fields-dropped"
        case pagesNotFollowed = "pages-not-followed"
        case schemeAdded = "scheme-added"
        case healthURLDropped = "health-url-dropped"
        case nameShortened = "name-shortened"
        case loginRemoved = "login-removed"
    }

    struct TooLarge: Error, Sendable {}

    static let maxImportEntries = 5000
    static let nameMax = 64

    static let ignoredFields = [
        "description", "abbr", "target", "color", "backgroundColor", "tags", "provider", "hotkey", "displayData",
    ]

    // MARK: - Public entry points

    /// The format of a parsed document, or nil when it is none of them or lists
    /// more entries than an import may read.
    static func detect(_ doc: JSONValue) -> Kind? {
        (try? detectSource(doc)) ?? nil
    }

    static func detectSource(_ doc: JSONValue) throws(TooLarge) -> Kind? {
        if case .object(let map) = doc {
            if map["sections"]?.arrayValue != nil || map["pages"]?.arrayValue != nil
                || map["appConfig"]?.objectValue != nil || map["pageInfo"]?.objectValue != nil {
                return .dashy
            }
            return nil
        }
        guard case .array(let groups) = doc, !groups.isEmpty else { return nil }
        var sawGroup = false
        var seen = 0
        for group in groups {
            guard let g = soleEntry(group), case .array(let entries) = g.value else { return nil }
            sawGroup = true
            for entry in entries {
                seen += 1
                if seen > maxImportEntries { throw TooLarge() }
                guard let e = soleEntry(entry), case .array(let rows) = e.value else { continue }
                for row in rows {
                    seen += 1
                    if seen > maxImportEntries { throw TooLarge() }
                    if case .object(let fields) = row, fields["href"] != nil || fields["abbr"] != nil {
                        return .homepageBookmarks
                    }
                }
            }
        }
        return sawGroup ? .homepageServices : nil
    }

    /// Parses one file's text and converts it. A file that cannot be read at all
    /// comes back as one skipped entry naming the file. `taken` is shared across
    /// files and receives every new id.
    static func convert(text: String, fileName: String, taken: inout Set<String>, untitledFolder: String) -> Output {
        func refuse(_ reason: SkipReason, _ detail: String = "") -> Output {
            Output(skipped: [Skipped(name: fileName, group: "", reason: reason.rawValue, detail: detail)])
        }
        let parsed: YAMLLite.Result
        do {
            parsed = try YAMLLite.parseTolerant(text)
        } catch let error as YAMLLiteError {
            return refuse(.fileYAML, String(error.line))
        } catch {
            return refuse(.fileTooLarge)
        }
        let kind: Kind
        do {
            guard let found = try detectSource(parsed.doc) else { return refuse(.fileUnknown) }
            kind = found
        } catch {
            return refuse(.fileTooLarge)
        }
        var out: Output
        do {
            out = try convert(kind: kind, doc: parsed.doc, taken: &taken, untitledFolder: untitledFolder)
        } catch {
            return refuse(.fileTooLarge)
        }
        let parseSkips = parsed.errors.map {
            Skipped(name: fileName, group: "", reason: SkipReason.unparsable.rawValue, detail: String($0.line))
        }
        out.skipped = parseSkips + out.skipped
        return out
    }

    /// Converts a parsed document of a detected kind. On `TooLarge`, `taken`
    /// keeps the ids handed out before the budget ran out.
    static func convert(kind: Kind, doc: JSONValue, taken: inout Set<String>, untitledFolder: String) throws(TooLarge) -> Output {
        var col = Collector(taken: taken)
        defer { taken = col.taken }
        switch kind {
        case .dashy: try col.convertDashy(doc, untitledFolder: untitledFolder)
        case .homepageBookmarks: try col.convertHomepageBookmarks(doc)
        case .homepageServices: try col.convertHomepageServices(doc)
        }
        return col.output
    }

    /// `containers` is the `containers` array of `/api/docker/labels`: objects
    /// with `container`, `labels` and `widget`.
    static func convertDockerLabels(_ containers: JSONValue, taken: inout Set<String>) throws(TooLarge) -> Output {
        struct Entry {
            let name: String
            let weight: Double
            let container: JSONValue
            let labels: [String: JSONValue]
            let order: Int
        }
        var groups: [String: [Entry]] = [:]
        var incomplete: [Skipped] = []
        var order = 0
        for c in containers.arrayValue ?? [] {
            let object = c.objectValue
            let labels = object?["labels"]?.objectValue ?? [:]
            let name = str(labels["name"])
            let group = str(labels["group"])
            if name.isEmpty || group.isEmpty {
                incomplete.append(Skipped(name: str(object?["container"]), group: "", reason: SkipReason.noNameOrGroup.rawValue, detail: nil))
                continue
            }
            let weight = jsNumber(labels["weight"])
            groups[group, default: []].append(Entry(
                name: name,
                weight: weight.isNaN ? 0 : weight,
                container: c,
                labels: labels,
                order: order
            ))
            order += 1
        }
        let byName: (String, String) -> ComparisonResult = { $0.compare($1, locale: Locale.current) }
        var doc: [JSONValue] = []
        for group in groups.keys.sorted(by: { byName($0, $1) == .orderedAscending }) {
            let entries = (groups[group] ?? []).sorted { a, b in
                let diff = a.weight - b.weight
                if diff != 0, !diff.isNaN { return diff < 0 }
                let names = byName(a.name, b.name)
                if names != .orderedSame { return names == .orderedAscending }
                return a.order < b.order
            }
            let rows: [JSONValue] = entries.map { e in
                var fields = e.labels
                fields["name"] = nil
                fields["group"] = nil
                fields["weight"] = nil
                fields["container"] = .string(str(e.container.objectValue?["container"]))
                if truthy(e.container.objectValue?["widget"]) { fields["widget"] = .bool(true) }
                return .object([e.name: .object(fields)])
            }
            doc.append(.object([group: .array(rows)]))
        }
        var out = try convert(kind: .homepageServices, doc: .array(doc), taken: &taken, untitledFolder: "")
        out.skipped = incomplete + out.skipped
        return out
    }

    static func insecureApps(_ items: [JSONValue]) -> [JSONValue] {
        items.filter(isInsecureApp)
    }

    /// Drops the certificate-skip request from every app, rather than storing false.
    static func clearSkipTls(_ items: [JSONValue]) -> [JSONValue] {
        items.map { item in
            guard isInsecureApp(item), case .object(var map) = item else { return item }
            map["skipTlsVerify"] = nil
            return .object(map)
        }
    }

    private static func isInsecureApp(_ item: JSONValue) -> Bool {
        guard case .object(let map) = item else { return false }
        return map["type"] == .string("app") && truthy(map["skipTlsVerify"])
    }

    // MARK: - Values

    static func str(_ v: JSONValue?) -> String {
        if case .string(let s) = v { return JSText.trim(s) }
        return ""
    }

    static func text(_ v: JSONValue?) -> String {
        switch v {
        case .string(let s): JSText.trim(s)
        case .number(let d): JSText.numberString(d)
        case .bool(let b): b ? "true" : "false"
        default: ""
        }
    }

    static func truthy(_ v: JSONValue?) -> Bool {
        switch v {
        case nil, .null: false
        case .bool(let b): b
        case .number(let d): d != 0 && !d.isNaN
        case .string(let s): !s.isEmpty
        case .object, .array: true
        }
    }

    static func jsString(_ v: JSONValue?) -> String {
        switch v {
        case nil: "undefined"
        case .null: "null"
        case .bool(let b): b ? "true" : "false"
        case .number(let d): JSText.numberString(d)
        case .string(let s): s
        case .object: "[object Object]"
        case .array(let list): list.map { item in
                if case .null = item { return "" }
                return jsString(item)
            }.joined(separator: ",")
        }
    }

    static func jsNumber(_ v: JSONValue?) -> Double {
        switch v {
        case nil: .nan
        case .null: 0
        case .bool(let b): b ? 1 : 0
        case .number(let d): d
        case .string(let s): JSText.toNumber(s)
        case .object: .nan
        case .array: JSText.toNumber(jsString(v))
        }
    }

    static func soleEntry(_ v: JSONValue) -> (key: String, value: JSONValue)? {
        guard case .object(let map) = v, map.count == 1, let first = map.first else { return nil }
        return (first.key, first.value)
    }

    // MARK: - Names and ids

    static func clampName(_ name: String) -> String {
        if name.utf16.count <= nameMax { return name }
        let characters = Array(name)
        return characters.count <= nameMax ? name : String(characters.prefix(nameMax))
    }

    static func cleanId(_ label: String, fallback: String) -> String {
        var out: [Unicode.Scalar] = []
        for c in label.unicodeScalars {
            let mapped: Unicode.Scalar = JSText.isASCIIAlnum(c) ? c : "_"
            if mapped == "_", out.last == "_" { continue }
            out.append(mapped)
        }
        if out.count > 32 { out = Array(out.prefix(32)) }
        if out.first == "_" { out.removeFirst() }
        if out.last == "_" { out.removeLast() }
        return out.isEmpty ? fallback : JSText.string(out)
    }

    static func newItemId(_ label: String, fallback: String, taken: Set<String>) -> String {
        let stem = cleanId(label, fallback: fallback)
        for _ in 0..<50 {
            let ms = UInt64(max(0, Date().timeIntervalSince1970 * 1000))
            let suffix = String(ms, radix: 36) + String(UInt32.random(in: .min ... .max), radix: 36)
                + String(UInt32.random(in: .min ... .max), radix: 36)
            let id = "\(stem)_\(suffix)"
            if !taken.contains(id) { return id }
        }
        var n = 2
        while taken.contains("\(stem)_\(n)") { n += 1 }
        return "\(stem)_\(n)"
    }

    // MARK: - Links

    static func isAbsoluteLink(_ href: String) -> Bool {
        let s = JSText.scalars(href)
        if let first = s.first, JSText.isASCIIAlpha(first) {
            var i = 1
            while i < s.count, isSchemeChar(s[i]) { i += 1 }
            if i < s.count, s[i] == ":" { return true }
        }
        return href.hasPrefix("//")
    }

    static func isSchemeChar(_ c: Unicode.Scalar) -> Bool {
        JSText.isASCIIAlnum(c) || c == "+" || c == "." || c == "-"
    }

    static func withScheme(_ href: String) -> String {
        let s = JSText.scalars(href)
        var i = 0
        while i < s.count, JSText.isASCIIAlnum(s[i]) || s[i] == "." || s[i] == "-" { i += 1 }
        guard i > 0, i < s.count, s[i] == ":" else { return href }
        i += 1
        let ds = i
        while i < s.count, JSText.isASCIIDigit(s[i]) { i += 1 }
        let digits = i - ds
        guard digits >= 1, digits <= 5 else { return href }
        if i == s.count || s[i] == "/" || s[i] == "?" || s[i] == "#" { return "http://\(href)" }
        return href
    }

    static let unsafeLinkSchemes: Set<String> = ["javascript", "data", "vbscript", "blob", "filesystem"]

    static func isSafeLinkUrl(_ value: String) -> Bool {
        if value.isEmpty { return true }
        let cleaned = value.unicodeScalars.filter { $0.value > 0x20 }
        guard let colon = cleaned.firstIndex(of: ":") else { return true }
        let scheme = JSText.string(cleaned[cleaned.startIndex..<colon]).lowercased()
        if scheme.contains(where: { $0 == "/" || $0 == "?" || $0 == "#" }) { return true }
        return !unsafeLinkSchemes.contains(scheme)
    }

    static func hasPlaceholder(_ href: String) -> Bool {
        let s = JSText.scalars(href)
        var p = 0
        while p + 1 < s.count {
            if s[p] == "{", s[p + 1] == "{", let close = s[(p + 2)...].firstIndex(of: "}"), close + 1 < s.count, s[close + 1] == "}" {
                return true
            }
            if s[p] == "$", s[p + 1] == "{", s[(p + 2)...].contains("}") { return true }
            p += 1
        }
        return false
    }

    static func loginMatch(_ s: [Unicode.Scalar], at p: Int) -> (keep: Int, end: Int)? {
        func userRun(from q: Int) -> Int? {
            var r = q
            var lastAt: Int?
            while r < s.count {
                let c = s[r]
                if JSText.isSpace(c) || c == "/" || c == "?" || c == "#" || c == "\\" { break }
                if c == "@" { lastAt = r }
                r += 1
            }
            return lastAt.map { $0 + 1 }
        }
        for word in ["https", "http", "wss", "ws", "ftp"] {
            let w = Array(word.unicodeScalars)
            guard p + w.count < s.count else { continue }
            var ok = true
            for (k, c) in w.enumerated() where JSText.asciiLower(s[p + k]) != c { ok = false; break }
            guard ok, s[p + w.count] == ":" else { continue }
            var q = p + w.count + 1
            while q < s.count, s[q] == "/" || s[q] == "\\" { q += 1 }
            if let end = userRun(from: q) { return (q, end) }
        }
        if p < s.count, JSText.isASCIIAlpha(s[p]) {
            var k = p + 1
            while k < s.count, isSchemeChar(s[k]) { k += 1 }
            if k + 2 < s.count, s[k] == ":", s[k + 1] == "/", s[k + 2] == "/", let end = userRun(from: k + 3) {
                return (k + 3, end)
            }
        }
        if p + 1 < s.count, s[p] == "/", s[p + 1] == "/", let end = userRun(from: p + 2) { return (p + 2, end) }
        return nil
    }

    static func withoutLoginInText(_ text: String) -> String {
        let s = JSText.scalars(text)
        var out: [Unicode.Scalar] = []
        var p = 0
        while p < s.count {
            if let m = loginMatch(s, at: p) {
                out += s[p..<m.keep]
                p = m.end
            } else {
                out.append(s[p])
                p += 1
            }
        }
        return JSText.string(out)
    }

    static func withoutLogin(_ href: String) -> String {
        if href.isEmpty { return href }
        guard let url = WebURL.parse(href) else {
            let s = JSText.scalars(href)
            guard let m = loginMatch(s, at: 0) else { return href }
            return JSText.string(s[0..<m.keep] + s[m.end...])
        }
        if !url.hasCredentials { return href }
        return url.hrefWithoutCredentials
    }

    // MARK: - Icons

    static func convertIcon(_ raw: JSONValue?) -> (iconUrl: String, dropped: Bool) {
        let s = str(raw)
        if s.isEmpty { return ("", false) }
        if Collector.isWebURL(s) {
            guard let url = WebURL.parse(s) else { return ("", true) }
            return url.host == "cdn.jsdelivr.net" ? (s, false) : ("", true)
        }
        if s.contains("/") { return ("", true) }
        var body = JSText.scalars(s)
        if body.count >= 3 {
            let prefix = JSText.asciiLower(body[0..<3])
            if prefix == "sh-" || prefix == "hl-" { body = Array(body[3...]) }
        }
        var name = body
        for ext in ["png", "webp", "svg", "jpg", "jpeg", "gif", "ico"] {
            let e = ext.unicodeScalars.count
            if name.count > e, name[name.count - e - 1] == ".", JSText.asciiLower(name[(name.count - e)...]) == ext {
                name = Array(name[0..<(name.count - e - 1)])
                break
            }
        }
        let nameText = JSText.string(name)
        if name.isEmpty || name.contains(where: JSText.isSpace) || nameText == "favicon" { return ("", true) }
        let lowerName = JSText.asciiLower(name)
        for prefix in ["mdi-", "si-", "fa-", "fas-", "far-", "fal-", "fab-", "fad-"] where lowerName.hasPrefix(prefix) {
            return ("", true)
        }
        guard JSText.isASCIIAlnum(name[0]),
              name.allSatisfy({ JSText.isASCIIAlnum($0) || $0 == "." || $0 == "_" || $0 == "-" }) else {
            return ("", true)
        }
        return (nameText, false)
    }

    // MARK: - Conversion

    struct Collector {
        var taken: Set<String>
        var entries = 0
        var items: [JSONValue] = []
        var skipped: [Skipped] = []
        var notes: [Note] = []

        var output: Output { Output(items: items, skipped: skipped, notes: notes) }

        mutating func visit() throws(TooLarge) {
            entries += 1
            if entries > ForeignImport.maxImportEntries { throw TooLarge() }
        }

        mutating func skip(_ reason: SkipReason, _ name: String, _ group: String, _ detail: String = "") {
            skipped.append(Skipped(
                name: withoutLoginInText(name),
                group: group,
                reason: reason.rawValue,
                detail: detail.isEmpty ? nil : withoutLoginInText(detail)
            ))
        }

        mutating func note(_ code: NoteCode, _ name: String, _ group: String, _ detail: String = "") {
            notes.append(Note(
                name: withoutLoginInText(name),
                group: group,
                code: code.rawValue,
                detail: detail.isEmpty ? nil : withoutLoginInText(detail)
            ))
        }

        mutating func addApp(
            group: String,
            label fullLabel: String,
            href raw: String,
            iconUrl: String,
            container: String,
            pingUrl rawPing: String,
            skipTlsVerify: Bool = false
        ) -> String? {
            let label = clampName(fullLabel)
            let withHttp = withScheme(raw)
            if label.isEmpty {
                skip(.noLabel, withHttp, group)
                return nil
            }
            if withHttp.isEmpty {
                skip(.noHref, label, group)
                return nil
            }
            if hasPlaceholder(withHttp) {
                skip(.placeholderHref, label, group, withHttp)
                return nil
            }
            if !isAbsoluteLink(withHttp) {
                skip(.relativeHref, label, group, withHttp)
                return nil
            }
            if !isSafeLinkUrl(withHttp) {
                skip(.unsafeHref, label, group, withHttp)
                return nil
            }
            let href = withoutLogin(withHttp)
            var pingUrl = withScheme(rawPing)
            if !pingUrl.isEmpty, hasPlaceholder(pingUrl) || !Self.isWebURL(pingUrl) {
                note(.healthURLDropped, label, group, rawPing)
                pingUrl = ""
            }
            let pingBare = withoutLogin(pingUrl)
            let healthEnabled = !container.isEmpty || !pingUrl.isEmpty
            if healthEnabled, container.isEmpty, pingBare.isEmpty {
                skip(.noHref, label, group, "app.hcTargetRequired")
                return nil
            }
            let id = newItemId(label, fallback: "app", taken: taken)
            var item: [String: JSONValue] = [
                "id": .string(id),
                "type": .string("app"),
                "label": .string(label),
                "href": .string(href),
                "iconUrl": .string(iconUrl),
                "color": .string("dark"),
                "dock": .bool(false),
                "monitoring": .object([
                    "healthcheck": .object([
                        "enabled": .bool(healthEnabled),
                        "container": .string(container),
                        "pingUrl": .string(pingBare),
                    ]),
                    "activity": .object([
                        "enabled": .bool(false),
                        "url": .string(""),
                        "interval": .number(60),
                    ]),
                ]),
            ]
            if skipTlsVerify { item["skipTlsVerify"] = .bool(true) }
            taken.insert(id)
            items.append(.object(item))
            if withHttp != raw { note(.schemeAdded, label, group, raw) }
            if href != withHttp { note(.loginRemoved, label, group, href) }
            if pingBare != pingUrl { note(.loginRemoved, label, group, pingBare) }
            if label != fullLabel { note(.nameShortened, label, group) }
            return id
        }

        static func isWebURL(_ s: String) -> Bool {
            let lower = JSText.asciiLower(JSText.scalars(s).prefix(8))
            return lower.hasPrefix("http://") || lower.hasPrefix("https://")
        }

        mutating func addFolder(_ fullLabel: String, children: [String], at index: Int) {
            if children.isEmpty { return }
            let label = clampName(fullLabel)
            if label != fullLabel { note(.nameShortened, label, "") }
            let id = newItemId(label, fallback: "folder", taken: taken)
            taken.insert(id)
            items.insert(.object([
                "id": .string(id),
                "type": .string("folder"),
                "label": .string(label),
                "children": .array(children.map(JSONValue.string)),
            ]), at: index)
        }

        mutating func noteIgnored(_ src: [String: JSONValue], _ name: String, _ group: String) {
            let present = ForeignImport.ignoredFields.filter { field in
                guard let value = src[field] else { return false }
                if case .null = value { return false }
                if case .string("") = value { return false }
                return true
            }
            if !present.isEmpty { note(.fieldsDropped, name, group, present.joined(separator: ", ")) }
        }

        mutating func convertHomepageServices(_ doc: JSONValue) throws(TooLarge) {
            guard case .array(let groups) = doc else { return }
            for group in groups {
                guard let g = soleEntry(group), case .array(let entries) = g.value else {
                    skip(.unreadable, soleEntry(group)?.key ?? "", "")
                    continue
                }
                try walkServices(entries, groupLabel: g.key)
            }
        }

        mutating func walkServices(_ entries: [JSONValue], groupLabel: String) throws(TooLarge) {
            let at = items.count
            var children: [String] = []
            for entry in entries {
                try visit()
                guard let e = soleEntry(entry) else {
                    skip(.unreadable, "", groupLabel)
                    continue
                }
                let name = e.key
                if case .array(let nestedEntries) = e.value {
                    let nested = groupLabel.isEmpty ? name : "\(groupLabel) / \(name)"
                    note(.groupFlattened, name, groupLabel, nested)
                    try walkServices(nestedEntries, groupLabel: nested)
                    continue
                }
                guard case .object(let value) = e.value else {
                    skip(.unreadable, name, groupLabel)
                    continue
                }
                let icon = convertIcon(value["icon"])
                let hasServer = value["server"] != nil && !str(value["server"]).isEmpty
                guard let id = addApp(
                    group: groupLabel,
                    label: name,
                    href: str(value["href"]),
                    iconUrl: icon.iconUrl,
                    container: hasServer ? "" : str(value["container"]),
                    pingUrl: str(value["siteMonitor"])
                ) else { continue }
                children.append(id)
                if icon.dropped { note(.iconDropped, name, groupLabel, str(value["icon"])) }
                if hasServer, !str(value["container"]).isEmpty {
                    note(.containerOnRemote, name, groupLabel, str(value["server"]))
                }
                if !str(value["ping"]).isEmpty { note(.pingDropped, name, groupLabel, str(value["ping"])) }
                if truthy(value["widget"]) || truthy(value["widgets"]) { note(.widgetAsLink, name, groupLabel) }
                noteIgnored(value, name, groupLabel)
            }
            addFolder(groupLabel, children: children, at: at)
        }

        mutating func convertHomepageBookmarks(_ doc: JSONValue) throws(TooLarge) {
            guard case .array(let groups) = doc else { return }
            for group in groups {
                guard let g = soleEntry(group), case .array(let entries) = g.value else {
                    skip(.unreadable, soleEntry(group)?.key ?? "", "")
                    continue
                }
                let groupLabel = g.key
                let at = items.count
                var children: [String] = []
                for entry in entries {
                    try visit()
                    guard let e = soleEntry(entry) else {
                        skip(.unreadable, "", groupLabel)
                        continue
                    }
                    let name = e.key
                    let fields: [String: JSONValue]?
                    if case .array(let list) = e.value {
                        fields = list.lazy.compactMap(\.objectValue).first
                    } else {
                        fields = e.value.objectValue
                    }
                    guard let fields else {
                        skip(.unreadable, name, groupLabel)
                        continue
                    }
                    let icon = convertIcon(fields["icon"])
                    guard let id = addApp(
                        group: groupLabel,
                        label: name,
                        href: str(fields["href"]),
                        iconUrl: icon.iconUrl,
                        container: "",
                        pingUrl: ""
                    ) else { continue }
                    children.append(id)
                    if icon.dropped { note(.iconDropped, name, groupLabel, str(fields["icon"])) }
                    noteIgnored(fields, name, groupLabel)
                }
                addFolder(groupLabel, children: children, at: at)
            }
        }

        mutating func convertDashy(_ doc: JSONValue, untitledFolder: String) throws(TooLarge) {
            guard case .object(let root) = doc else { return }
            if let pages = root["pages"]?.arrayValue, !pages.isEmpty {
                note(.pagesNotFollowed, "", "", String(pages.count))
            }
            for section in root["sections"]?.arrayValue ?? [] {
                guard case .object(let sec) = section else {
                    skip(.unreadable, "", "")
                    continue
                }
                let named = text(sec["name"])
                let groupLabel = named.isEmpty ? untitledFolder : named
                let at = items.count
                var children: [String] = []
                if let list = sec["items"]?.arrayValue {
                    for item in list { try addDashyItem(item, viaSubItem: false, groupLabel: groupLabel, children: &children) }
                } else if sec["widgets"]?.arrayValue == nil {
                    skip(.unreadable, groupLabel, "")
                }
                if let widgets = sec["widgets"]?.arrayValue, !widgets.isEmpty {
                    note(.widgetsDropped, "", groupLabel, String(widgets.count))
                }
                addFolder(groupLabel, children: children, at: at)
            }
        }

        mutating func addDashyItem(_ raw: JSONValue, viaSubItem: Bool, groupLabel: String, children: inout [String]) throws(TooLarge) {
            try visit()
            guard case .object(let item) = raw else {
                skip(.unreadable, "", groupLabel)
                return
            }
            let title = text(item["title"])
            let icon = convertIcon(item["icon"])
            let href = str(item["url"])
            let check = item["statusCheck"] == .bool(true)
            let insecure = check && item["statusCheckAllowInsecure"] == .bool(true)
            let statusURL = str(item["statusCheckUrl"])
            guard let id = addApp(
                group: groupLabel,
                label: title,
                href: href,
                iconUrl: icon.iconUrl,
                container: "",
                pingUrl: check ? (statusURL.isEmpty ? href : statusURL) : "",
                skipTlsVerify: insecure
            ) else { return }
            children.append(id)
            if icon.dropped { note(.iconDropped, title, groupLabel, str(item["icon"])) }
            if viaSubItem { note(.subitemsFlattened, title, groupLabel) }
            if !str(item["localUrl"]).isEmpty { note(.localURLDropped, title, groupLabel, str(item["localUrl"])) }
            noteIgnored(item, title, groupLabel)
            for sub in item["subItems"]?.arrayValue ?? [] {
                try addDashyItem(sub, viaSubItem: true, groupLabel: groupLabel, children: &children)
            }
        }
    }
}

// MARK: - URL parsing

nonisolated struct WebURL {
    var scheme: String
    var hasCredentials: Bool
    var host: String?
    var port: Int?
    var path: String
    var query: String?
    var fragment: String?

    static let specialPorts: [String: Int?] = ["ftp": 21, "http": 80, "https": 443, "ws": 80, "wss": 443, "file": nil]

    var hrefWithoutCredentials: String {
        var out = scheme + ":"
        if let host {
            out += "//" + host
            if let port { out += ":" + String(port) }
        }
        out += path
        if let query { out += "?" + query }
        if let fragment { out += "#" + fragment }
        return out
    }

    static func parse(_ input: String) -> WebURL? {
        var s = Array(input.unicodeScalars)
        while let f = s.first, f.value <= 0x20 { s.removeFirst() }
        while let l = s.last, l.value <= 0x20 { s.removeLast() }
        s.removeAll { $0 == "\t" || $0 == "\n" || $0 == "\r" }

        guard let first = s.first, JSText.isASCIIAlpha(first) else { return nil }
        var i = 1
        while i < s.count, ForeignImport.isSchemeChar(s[i]) { i += 1 }
        guard i < s.count, s[i] == ":" else { return nil }
        let scheme = JSText.asciiLower(s[0..<i])
        let rest = Array(s[(i + 1)...])
        let special = specialPorts.keys.contains(scheme)

        if scheme == "file" {
            var r = rest[...]
            guard let a = r.first, a == "/" || a == "\\", r.count >= 2, r[r.startIndex + 1] == "/" || r[r.startIndex + 1] == "\\" else {
                return WebURL(scheme: scheme, hasCredentials: false, host: "", port: nil, path: "", query: nil, fragment: nil)
            }
            r = r.dropFirst(2)
            let hostText = Array(r.prefix { !($0 == "/" || $0 == "\\" || $0 == "?" || $0 == "#") })
            if !hostText.isEmpty, parseHost(hostText, special: true) == nil { return nil }
            return WebURL(scheme: scheme, hasCredentials: false, host: "", port: nil, path: "", query: nil, fragment: nil)
        }

        var r: ArraySlice<Unicode.Scalar>
        if special {
            r = rest[...]
            while let c = r.first, c == "/" || c == "\\" { r = r.dropFirst() }
        } else {
            guard rest.count >= 2, rest[0] == "/", rest[1] == "/" else {
                return WebURL(scheme: scheme, hasCredentials: false, host: nil, port: nil, path: "", query: nil, fragment: nil)
            }
            r = rest[2...]
        }
        let authorityEnd = r.firstIndex { $0 == "/" || $0 == "?" || $0 == "#" || (special && $0 == "\\") } ?? r.endIndex
        let authority = Array(r[r.startIndex..<authorityEnd])
        let remainder = Array(r[authorityEnd...])

        var hostPort = authority[...]
        var hasCredentials = false
        if let at = authority.lastIndex(of: "@") {
            let userinfo = authority[0..<at]
            let colon = userinfo.firstIndex(of: ":")
            let username = userinfo[userinfo.startIndex..<(colon ?? userinfo.endIndex)]
            let password = colon.map { userinfo[($0 + 1)...] } ?? []
            hasCredentials = !username.isEmpty || !password.isEmpty
            hostPort = authority[(at + 1)...]
            if hostPort.isEmpty { return nil }
        }
        var inBrackets = false
        var portColon: Int?
        for k in hostPort.indices {
            let c = hostPort[k]
            if c == "[" { inBrackets = true }
            if c == "]" { inBrackets = false }
            if c == ":", !inBrackets {
                portColon = k
                break
            }
        }
        let hostText = Array(hostPort[hostPort.startIndex..<(portColon ?? hostPort.endIndex)])
        var port: Int?
        if let portColon {
            if hostText.isEmpty { return nil }
            let digits = hostPort[(portColon + 1)...]
            guard digits.allSatisfy(JSText.isASCIIDigit) else { return nil }
            if !digits.isEmpty {
                var value = 0
                for d in digits {
                    value = value * 10 + Int(d.value - 0x30)
                    if value > 65535 { return nil }
                }
                port = value
            }
        }
        if special, hostText.isEmpty { return nil }
        let host: String
        if hostText.isEmpty {
            host = ""
        } else {
            guard let parsed = parseHost(hostText, special: special) else { return nil }
            host = parsed
        }
        if let p = port, let d = specialPorts[scheme], p == d { port = nil }

        var pathPart = remainder[...]
        var query: String?
        var fragment: String?
        if let hash = remainder.firstIndex(of: "#") {
            fragment = encode(remainder[(hash + 1)...], set: .fragment)
            pathPart = remainder[0..<hash]
        }
        if let q = pathPart.firstIndex(of: "?") {
            query = encode(pathPart[(q + 1)...], set: special ? .specialQuery : .query)
            pathPart = pathPart[pathPart.startIndex..<q]
        }
        let path = serializePath(Array(pathPart), special: special)
        return WebURL(scheme: scheme, hasCredentials: hasCredentials, host: host, port: port, path: path, query: query, fragment: fragment)
    }

    static func serializePath(_ part: [Unicode.Scalar], special: Bool) -> String {
        if !special && part.isEmpty { return "" }
        var body = part[...]
        if let c = body.first, c == "/" || (special && c == "\\") { body = body.dropFirst() }
        var segments: [String] = []
        var buffer: [Unicode.Scalar] = []
        var k = body.startIndex
        while true {
            let atEnd = k == body.endIndex
            if atEnd || body[k] == "/" || (special && body[k] == "\\") {
                let seg = encode(buffer[...], set: .path)
                let lower = seg.lowercased()
                if [".." , ".%2e", "%2e.", "%2e%2e"].contains(lower) {
                    if !segments.isEmpty { segments.removeLast() }
                    if atEnd { segments.append("") }
                } else if lower == "." || lower == "%2e" {
                    if atEnd { segments.append("") }
                } else {
                    segments.append(seg)
                }
                buffer = []
                if atEnd { break }
            } else {
                buffer.append(body[k])
            }
            k += 1
        }
        return segments.map { "/" + $0 }.joined()
    }

    enum EncodeSet {
        case fragment, query, specialQuery, path, c0

        func contains(_ c: Unicode.Scalar) -> Bool {
            let v = c.value
            if v < 0x20 || v > 0x7E { return true }
            switch self {
            case .c0: return false
            case .fragment: return [0x20, 0x22, 0x3C, 0x3E, 0x60].contains(v)
            case .query: return [0x20, 0x22, 0x23, 0x3C, 0x3E].contains(v)
            case .specialQuery: return [0x20, 0x22, 0x23, 0x27, 0x3C, 0x3E].contains(v)
            case .path: return [0x20, 0x22, 0x23, 0x3C, 0x3E, 0x3F, 0x5E, 0x60, 0x7B, 0x7D].contains(v)
            }
        }
    }

    static func encode(_ s: ArraySlice<Unicode.Scalar>, set: EncodeSet) -> String {
        var out = ""
        for c in s {
            if set.contains(c) {
                for byte in String(c).utf8 { out += String(format: "%%%02X", byte) }
            } else {
                out.unicodeScalars.append(c)
            }
        }
        return out
    }

    static let forbiddenHost: Set<UInt32> = [0x00, 0x09, 0x0A, 0x0D, 0x20, 0x23, 0x2F, 0x3A, 0x3C, 0x3E, 0x3F, 0x40, 0x5B, 0x5C, 0x5D, 0x5E, 0x7C]

    static func parseHost(_ input: [Unicode.Scalar], special: Bool) -> String? {
        if input.first == "[" {
            guard input.count >= 2, input.last == "]", let v6 = parseIPv6(Array(input[1..<(input.count - 1)])) else { return nil }
            return "[" + serializeIPv6(v6) + "]"
        }
        if !special {
            if input.contains(where: { forbiddenHost.contains($0.value) }) { return nil }
            return encode(input[...], set: .c0)
        }
        let decoded = String(decoding: percentDecode(input), as: UTF8.self)
        guard let ascii = domainToASCII(decoded) else { return nil }
        let scalars = Array(ascii.unicodeScalars)
        if scalars.contains(where: { forbiddenHost.contains($0.value) || $0.value < 0x20 || $0 == "%" || $0.value == 0x7F }) {
            return nil
        }
        if endsInNumber(scalars) {
            guard let v4 = parseIPv4(scalars) else { return nil }
            return [24, 16, 8, 0].map { String((v4 >> UInt64($0)) & 0xFF) }.joined(separator: ".")
        }
        return ascii
    }

    static func percentDecode(_ s: [Unicode.Scalar]) -> [UInt8] {
        let bytes = Array(JSText.string(s).utf8)
        var out: [UInt8] = []
        var i = 0
        while i < bytes.count {
            if bytes[i] == 0x25, i + 2 < bytes.count, let hi = hexValue(bytes[i + 1]), let lo = hexValue(bytes[i + 2]) {
                out.append(hi << 4 | lo)
                i += 3
            } else {
                out.append(bytes[i])
                i += 1
            }
        }
        return out
    }

    static func hexValue(_ b: UInt8) -> UInt8? {
        switch b {
        case 0x30...0x39: b - 0x30
        case 0x41...0x46: b - 0x37
        case 0x61...0x66: b - 0x57
        default: nil
        }
    }

    static let ignoredInDomain: Set<UInt32> = [0xAD, 0x34F, 0x180B, 0x180C, 0x180D, 0x200B, 0x2060, 0xFEFF]

    /// Approximates UTS 46 for non-ASCII hosts: NFKC, lowercase, Punycode.
    static func domainToASCII(_ domain: String) -> String? {
        var result: String
        if domain.unicodeScalars.allSatisfy(\.isASCII) {
            result = JSText.asciiLower(domain.unicodeScalars)
        } else {
            var view = String.UnicodeScalarView()
            for c in domain.unicodeScalars {
                if ignoredInDomain.contains(c.value) || (0xFE00...0xFE0F).contains(c.value) { continue }
                if c == "\u{3002}" || c == "\u{FF0E}" || c == "\u{FF61}" {
                    view.append(".")
                } else {
                    view.append(c)
                }
            }
            let mapped = String(view).precomposedStringWithCompatibilityMapping.lowercased().precomposedStringWithCanonicalMapping
            var labels: [String] = []
            for label in mapped.split(separator: ".", omittingEmptySubsequences: false) {
                if label.unicodeScalars.allSatisfy(\.isASCII) {
                    labels.append(String(label))
                } else {
                    guard let encoded = punycode(label.unicodeScalars.map(\.value)) else { return nil }
                    labels.append("xn--" + encoded)
                }
            }
            result = labels.joined(separator: ".")
        }
        return result.isEmpty ? nil : result
    }

    static func punycode(_ input: [UInt32]) -> String? {
        let base: UInt32 = 36, tMin: UInt32 = 1, tMax: UInt32 = 26
        func digit(_ d: UInt32) -> Character {
            Character(Unicode.Scalar(d < 26 ? d + 97 : d + 22) ?? "a")
        }
        func adapt(_ delta: UInt32, _ numPoints: UInt32, _ first: Bool) -> UInt32 {
            var delta = first ? delta / 700 : delta / 2
            delta += delta / numPoints
            var k: UInt32 = 0
            while delta > ((base - tMin) * tMax) / 2 {
                delta /= base - tMin
                k += base
            }
            return k + (base - tMin + 1) * delta / (delta + 38)
        }
        var output = ""
        for c in input where c < 0x80 { output.append(Character(Unicode.Scalar(c) ?? "a")) }
        let b = UInt32(output.count)
        var h = b
        if b > 0 { output.append("-") }
        var n: UInt32 = 128
        var delta: UInt32 = 0
        var bias: UInt32 = 72
        while h < UInt32(input.count) {
            guard let m = input.filter({ $0 >= n }).min() else { return nil }
            let (mul, o1) = (m - n).multipliedReportingOverflow(by: h + 1)
            let (sum, o2) = delta.addingReportingOverflow(mul)
            if o1 || o2 { return nil }
            delta = sum
            n = m
            for c in input {
                if c < n { delta += 1 }
                if c == n {
                    var q = delta
                    var k = base
                    while true {
                        let t = k <= bias ? tMin : (k >= bias + tMax ? tMax : k - bias)
                        if q < t { break }
                        output.append(digit(t + (q - t) % (base - t)))
                        q = (q - t) / (base - t)
                        k += base
                    }
                    output.append(digit(q))
                    bias = adapt(delta, h + 1, h == b)
                    delta = 0
                    h += 1
                }
            }
            delta += 1
            n += 1
        }
        return output
    }

    static func endsInNumber(_ s: [Unicode.Scalar]) -> Bool {
        var parts = s.split(separator: ".", omittingEmptySubsequences: false).map(Array.init)
        if parts.last?.isEmpty == true {
            if parts.count == 1 { return false }
            parts.removeLast()
        }
        guard let last = parts.last else { return false }
        if !last.isEmpty, last.allSatisfy(JSText.isASCIIDigit) { return true }
        return parseIPv4Number(last) != nil
    }

    static func parseIPv4Number(_ input: [Unicode.Scalar]) -> UInt64? {
        if input.isEmpty { return nil }
        var s = input[...]
        var radix: UInt64 = 10
        if s.count >= 2, s[s.startIndex] == "0", s[s.startIndex + 1] == "x" || s[s.startIndex + 1] == "X" {
            s = s.dropFirst(2)
            radix = 16
        } else if s.count >= 2, s[s.startIndex] == "0" {
            s = s.dropFirst()
            radix = 8
        }
        var value: UInt64 = 0
        for c in s {
            guard let d = Character(c).hexDigitValue, UInt64(d) < radix else { return nil }
            value = min(value * radix + UInt64(d), 1 << 40)
        }
        return value
    }

    static func parseIPv4(_ s: [Unicode.Scalar]) -> UInt64? {
        var parts = s.split(separator: ".", omittingEmptySubsequences: false).map(Array.init)
        if parts.last?.isEmpty == true, parts.count > 1 { parts.removeLast() }
        if parts.count > 4 { return nil }
        var numbers: [UInt64] = []
        for part in parts {
            guard let n = parseIPv4Number(part) else { return nil }
            numbers.append(n)
        }
        guard let last = numbers.last else { return nil }
        if numbers.dropLast().contains(where: { $0 > 255 }) { return nil }
        let limit = UInt64(1) << UInt64(8 * (5 - numbers.count))
        if last >= limit { return nil }
        var ipv4 = last
        for (k, n) in numbers.dropLast().enumerated() { ipv4 += n << UInt64(8 * (3 - k)) }
        return ipv4
    }

    static func parseIPv6(_ s: [Unicode.Scalar]) -> [UInt16]? {
        var address = [UInt16](repeating: 0, count: 8)
        var pieceIndex = 0
        var compress: Int?
        var p = 0
        func c(_ offset: Int = 0) -> Unicode.Scalar? { p + offset < s.count ? s[p + offset] : nil }
        if c() == ":" {
            guard c(1) == ":" else { return nil }
            p += 2
            pieceIndex += 1
            compress = pieceIndex
        }
        while c() != nil {
            if pieceIndex == 8 { return nil }
            if c() == ":" {
                if compress != nil { return nil }
                p += 1
                pieceIndex += 1
                compress = pieceIndex
                continue
            }
            var value: UInt32 = 0
            var length = 0
            while length < 4, let ch = c(), let d = Character(ch).hexDigitValue, ch.isASCII {
                value = value * 16 + UInt32(d)
                p += 1
                length += 1
            }
            if c() == "." {
                if length == 0 { return nil }
                p -= length
                if pieceIndex > 6 { return nil }
                var numbersSeen = 0
                while c() != nil {
                    var piece: UInt32?
                    if numbersSeen > 0 {
                        if c() == ".", numbersSeen < 4 { p += 1 } else { return nil }
                    }
                    guard let ch = c(), JSText.isASCIIDigit(ch) else { return nil }
                    while let ch = c(), JSText.isASCIIDigit(ch) {
                        let number = ch.value - 0x30
                        if let current = piece {
                            if current == 0 { return nil }
                            piece = current * 10 + number
                        } else {
                            piece = number
                        }
                        if (piece ?? 0) > 255 { return nil }
                        p += 1
                    }
                    address[pieceIndex] = address[pieceIndex] &* 0x100 &+ UInt16(piece ?? 0)
                    numbersSeen += 1
                    if numbersSeen == 2 || numbersSeen == 4 { pieceIndex += 1 }
                }
                if numbersSeen != 4 { return nil }
                break
            } else if c() == ":" {
                p += 1
                if c() == nil { return nil }
            } else if c() != nil {
                return nil
            }
            address[pieceIndex] = UInt16(value)
            pieceIndex += 1
        }
        if let compress {
            var swaps = pieceIndex - compress
            pieceIndex = 7
            while pieceIndex != 0, swaps > 0 {
                address.swapAt(pieceIndex, compress + swaps - 1)
                pieceIndex -= 1
                swaps -= 1
            }
        } else if pieceIndex != 8 {
            return nil
        }
        return address
    }

    static func serializeIPv6(_ a: [UInt16]) -> String {
        var bestStart = -1, bestLen = 0
        var k = 0
        while k < 8 {
            if a[k] == 0 {
                var e = k
                while e < 8, a[e] == 0 { e += 1 }
                if e - k > bestLen, e - k >= 2 {
                    bestStart = k
                    bestLen = e - k
                }
                k = e
            } else {
                k += 1
            }
        }
        var out = ""
        var ignore0 = false
        for i in 0..<8 {
            if ignore0, a[i] == 0 { continue }
            ignore0 = false
            if i == bestStart {
                out += i == 0 ? "::" : ":"
                ignore0 = true
                continue
            }
            out += String(a[i], radix: 16)
            if i != 7 { out += ":" }
        }
        return out
    }
}
