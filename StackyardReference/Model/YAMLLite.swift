import Foundation

nonisolated struct YAMLLiteError: Error, Equatable, Sendable {
    let line: Int
    let reason: String

    var message: String { "Line \(line): \(reason)" }
}

nonisolated struct YAMLTooLargeError: Error, Equatable, Sendable {}

/// Drops and reports each node it cannot read. Throws `YAMLLiteError` when the
/// file cannot be scanned and `YAMLTooLargeError` past the merge-key budget.
nonisolated enum YAMLLite {
    struct Issue: Sendable, Equatable {
        let line: Int
        let reason: String
    }

    struct Result: Sendable {
        let doc: JSONValue
        let errors: [Issue]
    }

    static let maxMergedKeys = 50000
    static let flowDepth = 32

    static func parseTolerant(_ text: String) throws -> Result {
        let lines = try scan(text)
        var parser = Parser(lines: lines)
        guard let first = lines.first else { return Result(doc: .null, errors: []) }
        if first.indent != 0 { throw YAMLLiteError(line: first.line, reason: "unexpected indentation") }
        let doc = try parser.block(indent: 0)
        if parser.pos < lines.count {
            throw YAMLLiteError(line: lines[parser.pos].line, reason: "unexpected indentation")
        }
        return Result(doc: doc, errors: parser.errors)
    }

    // MARK: - Scanning

    struct Line {
        let indent: Int
        let text: [Unicode.Scalar]
        let line: Int
        let block: String?
    }

    static func scan(_ text: String) throws -> [Line] {
        var all = Array(text.unicodeScalars)
        if all.first == "\u{FEFF}" { all.removeFirst() }
        var rows: [[Unicode.Scalar]] = [[]]
        var k = 0
        while k < all.count {
            let c = all[k]
            if c == "\r" {
                rows.append([])
                if k + 1 < all.count, all[k + 1] == "\n" { k += 1 }
            } else if c == "\n" {
                rows.append([])
            } else {
                rows[rows.count - 1].append(c)
            }
            k += 1
        }
        if rows.count > 1, rows[rows.count - 1].isEmpty { rows.removeLast() }

        var out: [Line] = []
        var docs = 0
        var i = 0
        while i < rows.count {
            let raw = rows[i]
            let line = i + 1
            defer { i += 1 }
            let lead = JSText.leadingSpaceCount(raw)
            if lead == raw.count { continue }
            if raw[lead] == "#" { continue }
            var sp = 0
            while sp < raw.count, raw[sp] == " " { sp += 1 }
            if sp < raw.count, raw[sp] == "\t" {
                throw YAMLLiteError(line: line, reason: "tab indentation is not supported")
            }
            let trimmed = JSText.trim(raw)
            if trimmed == Array("---".unicodeScalars) {
                docs += 1
                if docs > 1 || !out.isEmpty {
                    throw YAMLLiteError(line: line, reason: "multi-document files are not supported")
                }
                continue
            }
            if trimmed == Array("...".unicodeScalars) {
                throw YAMLLiteError(line: line, reason: "multi-document files are not supported")
            }
            let indent = lead
            if let bm = matchBlockHeader(trimmed), !bm.head.isEmpty, !bm.head.contains("#") {
                var body: [[Unicode.Scalar]] = []
                var base = -1
                if !bm.digits.isEmpty {
                    base = bm.digits.count > 9 ? Int.max / 2 : indent + (Int(JSText.string(bm.digits)) ?? 0)
                }
                var j = i + 1
                while j < rows.count {
                    let r = rows[j]
                    let ri = JSText.leadingSpaceCount(r)
                    if ri == r.count {
                        body.append([])
                        j += 1
                        continue
                    }
                    if ri <= indent { break }
                    if base == -1 { base = ri }
                    if ri < base { break }
                    body.append(Array(r[base...]))
                    j += 1
                }
                let text = JSText.trim(bm.head) + [":"]
                out.append(Line(indent: indent, text: text, line: line, block: foldBlock(body, style: bm.style, chomp: bm.chomp)))
                i = j - 1
                continue
            }
            out.append(Line(indent: indent, text: trimmed, line: line, block: nil))
        }
        return out
    }

    struct BlockHeader {
        let head: [Unicode.Scalar]
        let style: Unicode.Scalar
        let chomp: Unicode.Scalar?
        let digits: [Unicode.Scalar]
    }

    static func matchBlockHeader(_ s: [Unicode.Scalar]) -> BlockHeader? {
        let n = s.count
        var c = 0
        while c < n {
            if JSText.isLineTerminator(s[c]) { return nil }
            if s[c] == ":" {
                var j = c + 1
                while j < n, JSText.isSpace(s[j]) { j += 1 }
                if j < n, s[j] == "|" || s[j] == ">" {
                    let style = s[j]
                    j += 1
                    var chomp: Unicode.Scalar?
                    if j < n, s[j] == "-" || s[j] == "+" {
                        chomp = s[j]
                        j += 1
                    }
                    let ds = j
                    while j < n, JSText.isASCIIDigit(s[j]) { j += 1 }
                    let digits = Array(s[ds..<j])
                    while j < n, JSText.isSpace(s[j]) { j += 1 }
                    if j == n { return BlockHeader(head: Array(s[0..<c]), style: style, chomp: chomp, digits: digits) }
                }
            }
            c += 1
        }
        return nil
    }

    static func foldBlock(_ raw: [[Unicode.Scalar]], style: Unicode.Scalar, chomp: Unicode.Scalar?) -> String {
        if raw.isEmpty { return "" }
        var body: [Unicode.Scalar] = []
        if style == "|" {
            for (i, row) in raw.enumerated() {
                if i > 0 { body.append("\n") }
                body += row
            }
        } else {
            for i in raw.indices {
                let cur = raw[i]
                if i == 0 {
                    body = cur
                    continue
                }
                let prev = raw[i - 1]
                let curLeads = cur.first.map(JSText.isSpace) ?? false
                let prevLeads = prev.first.map(JSText.isSpace) ?? false
                body.append(cur.isEmpty || prev.isEmpty || curLeads || prevLeads ? "\n" : " ")
                body += cur
            }
        }
        var stripped = body
        while stripped.last == "\n" { stripped.removeLast() }
        if chomp == "-" { return JSText.string(stripped) }
        if chomp == "+" { return JSText.string(body) + "\n" }
        return JSText.string(stripped) + (body.isEmpty ? "" : "\n")
    }

    // MARK: - Scalars

    static func unescapeDouble(_ s: [Unicode.Scalar]) -> String {
        var out = String.UnicodeScalarView()
        var i = 0
        while i < s.count {
            if s[i] == "\\", i + 1 < s.count {
                switch s[i + 1] {
                case "n": out.append("\n"); i += 2; continue
                case "r": out.append("\r"); i += 2; continue
                case "t": out.append("\t"); i += 2; continue
                case "\"", "\\", "/": out.append(s[i + 1]); i += 2; continue
                default: break
                }
            }
            out.append(s[i])
            i += 1
        }
        return String(out)
    }

    static func unquoteSingle(_ s: [Unicode.Scalar]) -> String {
        var out = String.UnicodeScalarView()
        var i = 0
        while i < s.count {
            out.append(s[i])
            i += (s[i] == "'" && i + 1 < s.count && s[i + 1] == "'") ? 2 : 1
        }
        return String(out)
    }

    static func scanDouble(_ s: [Unicode.Scalar], from start: Int) -> (content: [Unicode.Scalar], end: Int)? {
        var i = start + 1
        while i < s.count {
            let c = s[i]
            if c == "\"" { return (Array(s[(start + 1)..<i]), i + 1) }
            if c == "\\" {
                guard i + 1 < s.count, !JSText.isLineTerminator(s[i + 1]) else { return nil }
                i += 2
            } else {
                i += 1
            }
        }
        return nil
    }

    static func scanSingle(_ s: [Unicode.Scalar], from start: Int) -> (content: [Unicode.Scalar], end: Int)? {
        var i = start + 1
        while i < s.count {
            if s[i] == "'" {
                if i + 1 < s.count, s[i + 1] == "'" {
                    i += 2
                    continue
                }
                return (Array(s[(start + 1)..<i]), i + 1)
            }
            i += 1
        }
        return nil
    }

    static func onlyCommentAfter(_ s: [Unicode.Scalar], from: Int) -> Bool {
        var j = from
        while j < s.count, JSText.isSpace(s[j]) { j += 1 }
        if j == s.count { return true }
        guard s[j] == "#" else { return false }
        return !s[(j + 1)...].contains(where: JSText.isLineTerminator)
    }

    static func plain(_ s: [Unicode.Scalar]) -> JSONValue {
        switch JSText.string(s) {
        case "~", "null", "Null", "NULL": return .null
        case "true", "True", "TRUE", "yes", "Yes": return .bool(true)
        case "false", "False", "FALSE", "no", "No": return .bool(false)
        default: break
        }
        var body = s[...]
        let negative = body.first == "-"
        if negative { body = body.dropFirst() }
        if !body.isEmpty, body.allSatisfy(JSText.isASCIIDigit) {
            return .number(JSText.parseDecimal(negative: negative, int: Array(body), frac: []))
        }
        if let dot = body.firstIndex(of: ".") {
            let intPart = body[body.startIndex..<dot]
            let frac = body[(dot + 1)...]
            if !frac.isEmpty, intPart.allSatisfy(JSText.isASCIIDigit), frac.allSatisfy(JSText.isASCIIDigit) {
                return .number(JSText.parseDecimal(negative: negative, int: Array(intPart), frac: Array(frac)))
            }
        }
        return .string(JSText.string(s))
    }

    static func firstCommentCut(_ s: [Unicode.Scalar]) -> Int? {
        var i = 0
        while i + 1 < s.count {
            if JSText.isSpace(s[i]), s[i + 1] == "#" { return i }
            i += 1
        }
        return nil
    }

    // MARK: - Keys

    struct KeyMatch {
        let key: String
        let inline: [Unicode.Scalar]?
    }

    enum Tail {
        case fail
        case none
        case value([Unicode.Scalar])
    }

    static func colonTail(_ t: [Unicode.Scalar], colon: Int) -> Tail {
        let start = colon + 1
        if start >= t.count { return .none }
        guard JSText.isSpace(t[start]) else { return .fail }
        var k = start
        while k < t.count, JSText.isSpace(t[k]) { k += 1 }
        let value = Array(t[k...])
        if value.contains(where: JSText.isLineTerminator) { return .fail }
        return .value(value)
    }

    static func quotedKeyTail(_ t: [Unicode.Scalar], after end: Int) -> Tail {
        var j = end
        while j < t.count, JSText.isSpace(t[j]) { j += 1 }
        guard j < t.count, t[j] == ":" else { return .fail }
        return colonTail(t, colon: j)
    }

    static func matchKey(_ t: [Unicode.Scalar]) -> KeyMatch? {
        guard let first = t.first else { return nil }
        if first == "\"", let q = scanDouble(t, from: 0) {
            switch quotedKeyTail(t, after: q.end) {
            case .fail: break
            case .none: return KeyMatch(key: unescapeDouble(q.content), inline: nil)
            case .value(let v): return KeyMatch(key: unescapeDouble(q.content), inline: v)
            }
        } else if first == "'", let q = scanSingle(t, from: 0) {
            switch quotedKeyTail(t, after: q.end) {
            case .fail: break
            case .none: return KeyMatch(key: unquoteSingle(q.content), inline: nil)
            case .value(let v): return KeyMatch(key: unquoteSingle(q.content), inline: v)
            }
        }
        guard first != ":", first != "#", !JSText.isSpace(first) else { return nil }
        guard let c = t.firstIndex(where: { $0 == ":" || $0 == "#" }), t[c] == ":" else { return nil }
        let key = JSText.string(JSText.trim(Array(t[0..<c])))
        switch colonTail(t, colon: c) {
        case .fail: return nil
        case .none: return KeyMatch(key: key, inline: nil)
        case .value(let v): return KeyMatch(key: key, inline: v)
        }
    }

    static func isDash(_ t: [Unicode.Scalar]) -> Bool {
        t == ["-"] || (t.count >= 2 && t[0] == "-" && t[1] == " ")
    }

    static func blockAnchor(_ inline: [Unicode.Scalar]?) -> String {
        guard let inline else { return "" }
        let s = JSText.trim(inline)
        guard s.count >= 2, s[0] == "&", !s[1...].contains(where: JSText.isSpace) else { return "" }
        return JSText.string(Array(s[1...]))
    }

    static func refuseAnchor(_ t: [Unicode.Scalar], line: Int) throws {
        guard t.first == "&" else { return }
        let n = t.count
        var i = 1
        while i < n, !JSText.isSpace(t[i]) { i += 1 }
        guard i > 1, i < n else { return }
        var j = i
        while j < n, JSText.isSpace(t[j]) { j += 1 }
        guard j < n else { return }
        var k = j
        while k < n, !JSText.isSpace(t[k]) {
            if t[k] == ":", k > j { throw YAMLLiteError(line: line, reason: "an anchor on a key is not supported") }
            k += 1
        }
        var m = k
        while m < n, JSText.isSpace(t[m]) { m += 1 }
        if k < n, m < n, t[m] == ":" { throw YAMLLiteError(line: line, reason: "an anchor on a key is not supported") }
    }

    // MARK: - Parser

    struct Parser {
        let lines: [Line]
        var pos = 0
        var errors: [Issue] = []
        var anchors: [String: JSONValue] = [:]
        var merged = 0

        init(lines: [Line]) { self.lines = lines }

        mutating func block(indent: Int) throws -> JSONValue {
            isDash(lines[pos].text) ? try sequence(indent: indent) : try mapping(indent: indent)
        }

        mutating func recover(start: Int, indent: Int, error: any Error) throws {
            guard let e = error as? YAMLLiteError else { throw error }
            errors.append(Issue(line: e.line, reason: e.reason))
            pos = start + 1
            while pos < lines.count, lines[pos].indent > indent { pos += 1 }
        }

        mutating func sequence(indent: Int) throws -> JSONValue {
            var out: [JSONValue] = []
            while pos < lines.count {
                let l = lines[pos]
                if l.indent < indent { break }
                if l.indent > indent {
                    try recover(start: pos, indent: indent, error: YAMLLiteError(line: l.line, reason: "unexpected indentation"))
                    continue
                }
                if !isDash(l.text) { break }
                let start = pos
                do {
                    out.append(try sequenceEntry(indent: indent))
                } catch {
                    try recover(start: start, indent: indent, error: error)
                }
            }
            return .array(out)
        }

        mutating func sequenceEntry(indent: Int) throws -> JSONValue {
            let l = lines[pos]
            let after = Array(l.text[1...])
            let rest = JSText.trim(after)
            pos += 1
            let anchor = blockAnchor(rest)
            if rest.isEmpty || !anchor.isEmpty {
                var value = JSONValue.null
                if pos < lines.count, lines[pos].indent > indent { value = try block(indent: lines[pos].indent) }
                if !anchor.isEmpty { anchors[anchor] = value }
                return value
            }
            try refuseAnchor(rest, line: l.line)
            if isDash(rest) {
                throw YAMLLiteError(line: l.line, reason: "a sequence inside a sequence line is not supported")
            }
            if rest[0] == "{" || rest[0] == "[" { return try scalar(rest, line: l.line) }
            if let m = matchKey(rest) {
                let inner = indent + 1 + JSText.leadingSpaceCount(after)
                var map: [String: JSONValue] = [:]
                try assign(into: &map, m, line: l.line, indent: inner, own: l)
                while pos < lines.count, lines[pos].indent == inner {
                    if isDash(lines[pos].text) { break }
                    try mappingEntry(into: &map, indent: inner)
                }
                return .object(map)
            }
            return try scalar(rest, line: l.line)
        }

        mutating func store(_ value: JSONValue, key: String, anchor: String, into map: inout [String: JSONValue], line: Int) throws {
            if !anchor.isEmpty { anchors[anchor] = value }
            if key == "<<" {
                try merge(into: &map, value, line: line)
            } else {
                map[key] = value
            }
        }

        mutating func merge(into map: inout [String: JSONValue], _ value: JSONValue, line: Int) throws {
            let sources: [JSONValue]
            if case .array(let list) = value { sources = list } else { sources = [value] }
            for src in sources {
                guard case .object(let obj) = src else {
                    throw YAMLLiteError(line: line, reason: "a merge key needs a mapping")
                }
                merged += obj.count
                if merged > YAMLLite.maxMergedKeys { throw YAMLTooLargeError() }
                for (k, v) in obj where map[k] == nil { map[k] = v }
            }
        }

        mutating func assign(into map: inout [String: JSONValue], _ m: KeyMatch, line: Int, indent: Int, own: Line?) throws {
            let key = m.key
            if let block = own?.block {
                map[key] = .string(block)
                return
            }
            let anchor = blockAnchor(m.inline)
            if anchor.isEmpty, let inline = m.inline {
                let t = JSText.trim(inline)
                if !t.isEmpty, t[0] != "#" {
                    try store(try scalar(inline, line: line), key: key, anchor: anchor, into: &map, line: line)
                    return
                }
            }
            guard pos < lines.count else {
                try store(.null, key: key, anchor: anchor, into: &map, line: line)
                return
            }
            let next = lines[pos]
            if next.indent == indent, isDash(next.text) {
                try store(try sequence(indent: indent), key: key, anchor: anchor, into: &map, line: line)
                return
            }
            if next.indent <= indent {
                try store(.null, key: key, anchor: anchor, into: &map, line: line)
                return
            }
            try store(try block(indent: next.indent), key: key, anchor: anchor, into: &map, line: line)
        }

        mutating func mappingEntry(into map: inout [String: JSONValue], indent: Int) throws {
            let l = lines[pos]
            let start = pos
            do {
                try refuseAnchor(l.text, line: l.line)
                guard let m = matchKey(l.text) else {
                    throw YAMLLiteError(line: l.line, reason: "expected \"key: value\"")
                }
                pos += 1
                try assign(into: &map, m, line: l.line, indent: indent, own: l)
            } catch {
                try recover(start: start, indent: indent, error: error)
            }
        }

        mutating func mapping(indent: Int) throws -> JSONValue {
            var map: [String: JSONValue] = [:]
            while pos < lines.count {
                let l = lines[pos]
                if l.indent < indent { break }
                if l.indent > indent {
                    try recover(start: pos, indent: indent, error: YAMLLiteError(line: l.line, reason: "unexpected indentation"))
                    continue
                }
                if isDash(l.text) { break }
                try mappingEntry(into: &map, indent: indent)
            }
            return .object(map)
        }

        // MARK: Scalars and flow collections

        mutating func scalar(_ raw: [Unicode.Scalar], line: Int) throws -> JSONValue {
            let s = JSText.trim(raw)
            if s.isEmpty { return .string("") }
            if s[0] == "&" {
                var i = 1
                while i < s.count, !JSText.isSpace(s[i]) { i += 1 }
                if i > 1 {
                    if i == s.count { throw YAMLLiteError(line: line, reason: "an anchor on a block is not supported") }
                    var j = i
                    while j < s.count, JSText.isSpace(s[j]) { j += 1 }
                    let rest = Array(s[j...])
                    if JSText.trim(rest).isEmpty {
                        throw YAMLLiteError(line: line, reason: "an anchor on a block is not supported")
                    }
                    let value = try scalar(rest, line: line)
                    anchors[JSText.string(Array(s[1..<i]))] = value
                    return value
                }
            }
            if s[0] == "*", s.count > 1, !s[1...].contains(where: JSText.isSpace) {
                let name = JSText.string(Array(s[1...]))
                guard let value = anchors[name] else {
                    throw YAMLLiteError(line: line, reason: "an alias to a block anchor is not supported")
                }
                return value
            }
            if s[0] == "\"" {
                guard let q = scanDouble(s, from: 0), onlyCommentAfter(s, from: q.end) else {
                    throw YAMLLiteError(line: line, reason: "unterminated double-quoted value")
                }
                return .string(unescapeDouble(q.content))
            }
            if s[0] == "'" {
                guard let q = scanSingle(s, from: 0), onlyCommentAfter(s, from: q.end) else {
                    throw YAMLLiteError(line: line, reason: "unterminated single-quoted value")
                }
                return .string(unquoteSingle(q.content))
            }
            if s.count >= 2, (s[0] == "{" && s[1] == "{") || (s[0] == "$" && s[1] == "{") {
                guard let cut = firstCommentCut(s) else { return .string(JSText.string(s)) }
                return .string(JSText.string(JSText.trim(Array(s[0..<cut]))))
            }
            if s[0] == "{" || s[0] == "[" { return try parseFlow(s, line: line) }
            guard let cut = firstCommentCut(s) else { return plain(s) }
            return plain(JSText.trim(Array(s[0..<cut])))
        }

        struct Flow {
            let s: [Unicode.Scalar]
            var i: Int
            let line: Int

            var current: Unicode.Scalar? { i < s.count ? s[i] : nil }

            mutating func skipSpace() {
                while i < s.count, JSText.isSpace(s[i]) { i += 1 }
            }
        }

        static func isFlowEnd(_ c: Unicode.Scalar?) -> Bool {
            c == "," || c == "]" || c == "}"
        }

        func flowNode(_ p: inout Flow, depth: Int) throws -> JSONValue {
            if depth > YAMLLite.flowDepth { throw YAMLLiteError(line: p.line, reason: "flow collection nested too deeply") }
            p.skipSpace()
            guard let c = p.current else { throw YAMLLiteError(line: p.line, reason: "unterminated flow collection") }
            if c == "[" || c == "{" { return try flowCollection(&p, depth: depth) }
            if c == "\"" || c == "'" { return try flowQuoted(&p) }
            let start = p.i
            while p.i < p.s.count, !Self.isFlowEnd(p.s[p.i]) {
                if p.s[p.i] == ":" {
                    let next: Unicode.Scalar? = p.i + 1 < p.s.count ? p.s[p.i + 1] : nil
                    if next.map({ JSText.isSpace($0) || Self.isFlowEnd($0) }) ?? true { break }
                }
                p.i += 1
            }
            let text = JSText.trim(Array(p.s[start..<p.i]))
            if text.count > 1, text[0] == "*", !text[1...].contains(where: JSText.isSpace) {
                guard let value = anchors[JSText.string(Array(text[1...]))] else {
                    throw YAMLLiteError(line: p.line, reason: "an alias to a block anchor is not supported")
                }
                return value
            }
            return YAMLLite.plain(text)
        }

        func flowQuoted(_ p: inout Flow) throws -> JSONValue {
            let double = p.s[p.i] == "\""
            guard let q = double ? scanDouble(p.s, from: p.i) : scanSingle(p.s, from: p.i) else {
                throw YAMLLiteError(line: p.line, reason: "unterminated \(double ? "double" : "single")-quoted value")
            }
            p.i = q.end
            return .string(double ? unescapeDouble(q.content) : unquoteSingle(q.content))
        }

        func flowCollection(_ p: inout Flow, depth: Int) throws -> JSONValue {
            let seq = p.s[p.i] == "["
            p.i += 1
            let close: Unicode.Scalar = seq ? "]" : "}"
            var list: [JSONValue] = []
            var map: [String: JSONValue] = [:]
            var result: JSONValue { seq ? .array(list) : .object(map) }
            p.skipSpace()
            if p.current == close {
                p.i += 1
                return result
            }
            while true {
                let node = try flowNode(&p, depth: depth + 1)
                p.skipSpace()
                if seq {
                    list.append(node)
                } else {
                    var value = JSONValue.null
                    if p.current == ":" {
                        p.i += 1
                        p.skipSpace()
                        if !Self.isFlowEnd(p.current ?? ",") { value = try flowNode(&p, depth: depth + 1) }
                    }
                    let key: String
                    switch node {
                    case .object, .array: throw YAMLLiteError(line: p.line, reason: "flow mapping key is not text")
                    case .null: key = "null"
                    case .bool(let b): key = b ? "true" : "false"
                    case .number(let d): key = JSText.numberString(d)
                    case .string(let s): key = s
                    }
                    map[key] = value
                    p.skipSpace()
                }
                if p.current == "," {
                    p.i += 1
                    p.skipSpace()
                    if p.current == close {
                        p.i += 1
                        return result
                    }
                    continue
                }
                if p.current == close {
                    p.i += 1
                    return result
                }
                throw YAMLLiteError(line: p.line, reason: "unterminated flow collection")
            }
        }

        func parseFlow(_ s: [Unicode.Scalar], line: Int) throws -> JSONValue {
            var p = Flow(s: s, i: 0, line: line)
            let out = try flowCollection(&p, depth: 0)
            p.skipSpace()
            if p.i < s.count, s[p.i] != "#" {
                throw YAMLLiteError(line: line, reason: "trailing text after a flow collection")
            }
            return out
        }
    }
}

nonisolated enum JSText {
    /// Must stay JavaScript's `\s` set. Swift's `\s` differs and changes where keys and comments split.
    static func isSpace(_ c: Unicode.Scalar) -> Bool {
        switch c.value {
        case 0x09...0x0D, 0x20, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF:
            return true
        default:
            return false
        }
    }

    static func isLineTerminator(_ c: Unicode.Scalar) -> Bool {
        c == "\n" || c == "\r" || c == "\u{2028}" || c == "\u{2029}"
    }

    static func isASCIIDigit(_ c: Unicode.Scalar) -> Bool { c.value >= 0x30 && c.value <= 0x39 }

    static func isASCIIAlpha(_ c: Unicode.Scalar) -> Bool {
        (c.value >= 0x41 && c.value <= 0x5A) || (c.value >= 0x61 && c.value <= 0x7A)
    }

    static func isASCIIAlnum(_ c: Unicode.Scalar) -> Bool { isASCIIAlpha(c) || isASCIIDigit(c) }

    static func asciiLower(_ c: Unicode.Scalar) -> Unicode.Scalar {
        (c.value >= 0x41 && c.value <= 0x5A) ? Unicode.Scalar(c.value + 32) ?? c : c
    }

    static func asciiLower(_ s: some Collection<Unicode.Scalar>) -> String {
        var out = String.UnicodeScalarView()
        for c in s { out.append(asciiLower(c)) }
        return String(out)
    }

    static func scalars(_ s: String) -> [Unicode.Scalar] { Array(s.unicodeScalars) }

    static func string(_ s: some Sequence<Unicode.Scalar>) -> String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: s)
        return String(view)
    }

    static func leadingSpaceCount(_ s: [Unicode.Scalar]) -> Int {
        var i = 0
        while i < s.count, isSpace(s[i]) { i += 1 }
        return i
    }

    static func trim(_ s: [Unicode.Scalar]) -> [Unicode.Scalar] {
        var lo = 0
        var hi = s.count
        while lo < hi, isSpace(s[lo]) { lo += 1 }
        while hi > lo, isSpace(s[hi - 1]) { hi -= 1 }
        return Array(s[lo..<hi])
    }

    static func trim(_ s: String) -> String { string(trim(scalars(s))) }

    static func utf16Length(_ s: String) -> Int { s.utf16.count }

    static func parseDecimal(negative: Bool, int: [Unicode.Scalar], frac: [Unicode.Scalar]) -> Double {
        var text = negative ? "-" : ""
        text += int.isEmpty ? "0" : string(int)
        if !frac.isEmpty { text += "." + string(frac) }
        return Double(text) ?? .nan
    }

    static func numberString(_ d: Double) -> String {
        if d.isNaN { return "NaN" }
        if d.isInfinite { return d < 0 ? "-Infinity" : "Infinity" }
        if d == 0 { return "0" }
        let sign = d < 0 ? "-" : ""
        let desc = abs(d).description
        let parts = desc.split(separator: "e", omittingEmptySubsequences: false)
        let mantissa = String(parts[0])
        let exp = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
        let mParts = mantissa.split(separator: ".", omittingEmptySubsequences: false)
        let intPart = String(mParts[0])
        let fracPart = mParts.count > 1 ? String(mParts[1]) : ""
        var digits = Array(intPart + fracPart)
        var n = intPart.count + exp
        while digits.first == "0" {
            digits.removeFirst()
            n -= 1
        }
        while digits.last == "0" { digits.removeLast() }
        let k = digits.count
        let ds = String(digits)
        if k <= n && n <= 21 { return sign + ds + String(repeating: "0", count: n - k) }
        if 0 < n && n <= 21 { return sign + String(digits[0..<n]) + "." + String(digits[n...]) }
        if -6 < n && n <= 0 { return sign + "0." + String(repeating: "0", count: -n) + ds }
        let e = n - 1
        let expText = (e >= 0 ? "+" : "-") + String(abs(e))
        if k == 1 { return sign + ds + "e" + expText }
        return sign + String(digits[0]) + "." + String(digits[1...]) + "e" + expText
    }

    static func toNumber(_ s: String) -> Double {
        let t = trim(s)
        if t.isEmpty { return 0 }
        let lower = t.lowercased()
        if t == "Infinity" || t == "+Infinity" { return .infinity }
        if t == "-Infinity" { return -.infinity }
        for (prefix, radix) in [("0x", 16), ("0o", 8), ("0b", 2)] where lower.hasPrefix(prefix) {
            let body = lower.dropFirst(2)
            guard !body.isEmpty else { return .nan }
            var value = 0.0
            for c in body {
                guard let digit = c.hexDigitValue, digit < radix else { return .nan }
                value = value * Double(radix) + Double(digit)
            }
            return value
        }
        let chars = Array(t.unicodeScalars)
        var i = 0
        if i < chars.count, chars[i] == "+" || chars[i] == "-" { i += 1 }
        var digitsSeen = false
        while i < chars.count, isASCIIDigit(chars[i]) { i += 1; digitsSeen = true }
        if i < chars.count, chars[i] == "." {
            i += 1
            while i < chars.count, isASCIIDigit(chars[i]) { i += 1; digitsSeen = true }
        }
        guard digitsSeen else { return .nan }
        if i < chars.count, chars[i] == "e" || chars[i] == "E" {
            i += 1
            if i < chars.count, chars[i] == "+" || chars[i] == "-" { i += 1 }
            let es = i
            while i < chars.count, isASCIIDigit(chars[i]) { i += 1 }
            if i == es { return .nan }
        }
        guard i == chars.count else { return .nan }
        var text = t
        if text.hasPrefix("+") { text.removeFirst() }
        if text.hasPrefix(".") { text = "0" + text }
        if text.hasPrefix("-.") { text = "-0" + text.dropFirst() }
        return Double(text) ?? .nan
    }
}
