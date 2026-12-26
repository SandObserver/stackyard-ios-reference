import CoreGraphics
import Foundation

/// A small SVG reader for icons: shapes, paths, fills, strokes, opacity,
/// transforms and linear and radial gradients. A document that uses anything
/// else gives nil, and the tile shows its letter.
nonisolated struct SVGDrawing: Sendable {
    let viewBox: CGRect
    fileprivate let root: Node

    init?(data: Data) {
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.shouldResolveExternalEntities = false
        guard parser.parse(), !reader.unsupported, let root = reader.root else { return nil }
        let a = root.attributes
        if let box = a["viewBox"].map(Self.numbers), box.count == 4, box[2] > 0, box[3] > 0 {
            viewBox = CGRect(x: box[0], y: box[1], width: box[2], height: box[3])
        } else if let w = a["width"].flatMap(Self.length), let h = a["height"].flatMap(Self.length), w > 0, h > 0 {
            viewBox = CGRect(x: 0, y: 0, width: w, height: h)
        } else {
            return nil
        }
        self.root = root
        gradients = reader.gradients
    }

    fileprivate let gradients: [String: Gradient]

    /// Draws the document centred in `rect`, keeping its proportions.
    func draw(in context: CGContext, rect: CGRect) {
        let scale = min(rect.width / viewBox.width, rect.height / viewBox.height)
        context.saveGState()
        context.translateBy(x: rect.midX - viewBox.width * scale / 2, y: rect.midY - viewBox.height * scale / 2)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -viewBox.minX, y: -viewBox.minY)
        draw(root, in: context, inherited: Style())
        context.restoreGState()
    }

    // MARK: Drawing

    private func draw(_ node: Node, in context: CGContext, inherited: Style) {
        let style = inherited.applying(node.attributes)
        guard style.display else { return }
        context.saveGState()
        defer { context.restoreGState() }
        if let t = node.attributes["transform"] { context.concatenate(Self.transform(t)) }
        let layered = style.opacity < 1
        if layered {
            context.setAlpha(style.opacity)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        defer { if layered { context.endTransparencyLayer() } }
        switch node.name {
        case "svg", "g", "a":
            var child = style
            child.opacity = 1
            for c in node.children { draw(c, in: context, inherited: child) }
        default:
            guard let path = Self.shape(node) else { return }
            paint(path, style: style, in: context)
        }
    }

    private func paint(_ path: CGPath, style: Style, in context: CGContext) {
        if let fill = style.fill {
            context.saveGState()
            context.addPath(path)
            switch fill {
            case .color(let c):
                context.setFillColor(c.copy(alpha: c.alpha * style.fillOpacity) ?? c)
                context.fillPath(using: style.evenOdd ? .evenOdd : .winding)
            case .gradient(let id):
                if let g = gradients[id] {
                    context.clip(using: style.evenOdd ? .evenOdd : .winding)
                    context.setAlpha(style.fillOpacity)
                    g.draw(in: context, bounds: path.boundingBoxOfPath, gradients: gradients)
                }
            }
            context.restoreGState()
        }
        if let stroke = style.stroke, style.strokeWidth > 0 {
            context.saveGState()
            context.addPath(path)
            context.setLineWidth(style.strokeWidth)
            context.setLineCap(style.lineCap)
            context.setLineJoin(style.lineJoin)
            context.setMiterLimit(style.miterLimit)
            switch stroke {
            case .color(let c):
                context.setStrokeColor(c.copy(alpha: c.alpha * style.strokeOpacity) ?? c)
                context.strokePath()
            case .gradient(let id):
                if let g = gradients[id] {
                    context.replacePathWithStrokedPath()
                    let box = context.boundingBoxOfPath
                    context.clip()
                    context.setAlpha(style.strokeOpacity)
                    g.draw(in: context, bounds: box, gradients: gradients)
                }
            }
            context.restoreGState()
        }
    }

    private static func shape(_ node: Node) -> CGPath? {
        let a = node.attributes
        func n(_ key: String, _ fallback: CGFloat = 0) -> CGFloat { a[key].flatMap(length) ?? fallback }
        switch node.name {
        case "path":
            return a["d"].flatMap(PathData.parse)
        case "rect":
            let r = CGRect(x: n("x"), y: n("y"), width: n("width"), height: n("height"))
            guard r.width > 0, r.height > 0 else { return nil }
            var rx = a["rx"].flatMap(length)
            var ry = a["ry"].flatMap(length)
            if rx == nil { rx = ry }
            if ry == nil { ry = rx }
            let cx = min(rx ?? 0, r.width / 2), cy = min(ry ?? 0, r.height / 2)
            return cx > 0 && cy > 0 ? CGPath(roundedRect: r, cornerWidth: cx, cornerHeight: cy, transform: nil) : CGPath(rect: r, transform: nil)
        case "circle":
            let r = n("r")
            guard r > 0 else { return nil }
            return CGPath(ellipseIn: CGRect(x: n("cx") - r, y: n("cy") - r, width: 2 * r, height: 2 * r), transform: nil)
        case "ellipse":
            let rx = n("rx"), ry = n("ry")
            guard rx > 0, ry > 0 else { return nil }
            return CGPath(ellipseIn: CGRect(x: n("cx") - rx, y: n("cy") - ry, width: 2 * rx, height: 2 * ry), transform: nil)
        case "line":
            let p = CGMutablePath()
            p.move(to: CGPoint(x: n("x1"), y: n("y1")))
            p.addLine(to: CGPoint(x: n("x2"), y: n("y2")))
            return p
        case "polyline", "polygon":
            let v = numbers(a["points"] ?? "")
            guard v.count >= 4 else { return nil }
            let p = CGMutablePath()
            p.move(to: CGPoint(x: v[0], y: v[1]))
            var i = 2
            while i + 1 < v.count {
                p.addLine(to: CGPoint(x: v[i], y: v[i + 1]))
                i += 2
            }
            if node.name == "polygon" { p.closeSubpath() }
            return p
        default:
            return nil
        }
    }

    // MARK: Values

    static func numbers(_ text: String) -> [CGFloat] {
        var scanner = NumberScanner(text)
        var out: [CGFloat] = []
        while let v = scanner.next() { out.append(v) }
        return out
    }

    static func length(_ text: String) -> CGFloat? {
        let t = text.trimmingCharacters(in: .whitespaces)
        for unit in ["px", "pt"] where t.hasSuffix(unit) {
            guard let v = Double(t.dropLast(2)) else { return nil }
            return CGFloat(v)
        }
        return Double(t).map { CGFloat($0) }
    }

    static func transform(_ text: String) -> CGAffineTransform {
        var result = CGAffineTransform.identity
        let pattern = #"(matrix|translate|scale|rotate|skewX|skewY)\s*\(([^)]*)\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return result }
        for m in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let nameRange = Range(m.range(at: 1), in: text), let argRange = Range(m.range(at: 2), in: text) else { continue }
            let v = numbers(String(text[argRange]))
            let t: CGAffineTransform
            switch text[nameRange] {
            case "matrix" where v.count == 6: t = CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5])
            case "translate" where !v.isEmpty: t = CGAffineTransform(translationX: v[0], y: v.count > 1 ? v[1] : 0)
            case "scale" where !v.isEmpty: t = CGAffineTransform(scaleX: v[0], y: v.count > 1 ? v[1] : v[0])
            case "rotate" where !v.isEmpty:
                let r = CGAffineTransform(rotationAngle: v[0] * .pi / 180)
                t = v.count == 3
                    ? CGAffineTransform(translationX: -v[1], y: -v[2]).concatenating(r).concatenating(CGAffineTransform(translationX: v[1], y: v[2]))
                    : r
            case "skewX" where !v.isEmpty: t = CGAffineTransform(a: 1, b: 0, c: tan(v[0] * .pi / 180), d: 1, tx: 0, ty: 0)
            case "skewY" where !v.isEmpty: t = CGAffineTransform(a: 1, b: tan(v[0] * .pi / 180), c: 0, d: 1, tx: 0, ty: 0)
            default: continue
            }
            result = t.concatenating(result)
        }
        return result
    }

    static func color(_ raw: String) -> CGColor? {
        let s = raw.trimmingCharacters(in: .whitespaces).lowercased()
        func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
            CGColor(srgbRed: r, green: g, blue: b, alpha: a)
        }
        if s.hasPrefix("#") {
            let hex = String(s.dropFirst())
            let full: String
            switch hex.count {
            case 3, 4: full = hex.map { "\($0)\($0)" }.joined()
            case 6, 8: full = hex
            default: return nil
            }
            guard let v = UInt64(full, radix: 16) else { return nil }
            if full.count == 8 {
                return rgb(CGFloat((v >> 24) & 0xFF) / 255, CGFloat((v >> 16) & 0xFF) / 255, CGFloat((v >> 8) & 0xFF) / 255, CGFloat(v & 0xFF) / 255)
            }
            return rgb(CGFloat((v >> 16) & 0xFF) / 255, CGFloat((v >> 8) & 0xFF) / 255, CGFloat(v & 0xFF) / 255)
        }
        if s.hasPrefix("rgb") {
            let parts = s.drop { $0 != "(" }.dropFirst().prefix { $0 != ")" }.split(separator: ",")
            let v = parts.map { part -> CGFloat in
                let t = part.trimmingCharacters(in: .whitespaces)
                if t.hasSuffix("%") { return CGFloat(Double(t.dropLast()) ?? 0) / 100 * 255 }
                return CGFloat(Double(t) ?? 0)
            }
            guard v.count >= 3 else { return nil }
            return rgb(v[0] / 255, v[1] / 255, v[2] / 255, v.count > 3 ? v[3] : 1)
        }
        let named: [String: UInt32] = [
            "black": 0x000000, "white": 0xFFFFFF, "red": 0xFF0000, "green": 0x008000, "blue": 0x0000FF,
            "yellow": 0xFFFF00, "orange": 0xFFA500, "gray": 0x808080, "grey": 0x808080, "silver": 0xC0C0C0,
            "purple": 0x800080, "navy": 0x000080, "teal": 0x008080, "maroon": 0x800000, "lime": 0x00FF00,
            "aqua": 0x00FFFF, "cyan": 0x00FFFF, "fuchsia": 0xFF00FF, "magenta": 0xFF00FF, "olive": 0x808000,
            "currentcolor": 0x000000,
        ]
        if s == "transparent" { return rgb(0, 0, 0, 0) }
        guard let v = named[s] else { return nil }
        return rgb(CGFloat((v >> 16) & 0xFF) / 255, CGFloat((v >> 8) & 0xFF) / 255, CGFloat(v & 0xFF) / 255)
    }
}

// MARK: Tree

nonisolated fileprivate final class Node: @unchecked Sendable {
    let name: String
    let attributes: [String: String]
    var children: [Node] = []

    init(name: String, attributes: [String: String]) {
        self.name = name
        var merged = attributes
        if let style = attributes["style"] {
            for declaration in style.split(separator: ";") {
                let pair = declaration.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                if pair.count == 2 { merged[pair[0]] = pair[1] }
            }
        }
        self.attributes = merged
    }
}

nonisolated fileprivate enum Paint: Sendable {
    case color(CGColor)
    case gradient(String)

    static func parse(_ raw: String) -> Paint?? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        if s == "none" { return .some(nil) }
        if s.hasPrefix("url(") {
            let id = s.dropFirst(4).prefix { $0 != ")" }.trimmingCharacters(in: CharacterSet(charactersIn: "#'\" "))
            return .some(.gradient(id))
        }
        return SVGDrawing.color(s).map { .some(.color($0)) }
    }
}

nonisolated fileprivate struct Style: Sendable {
    var fill: Paint? = .color(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
    var stroke: Paint?
    var strokeWidth: CGFloat = 1
    var fillOpacity: CGFloat = 1
    var strokeOpacity: CGFloat = 1
    var opacity: CGFloat = 1
    var evenOdd = false
    var lineCap: CGLineCap = .butt
    var lineJoin: CGLineJoin = .miter
    var miterLimit: CGFloat = 4
    var display = true

    func applying(_ a: [String: String]) -> Style {
        var s = self
        if let v = a["fill"], let p = Paint.parse(v) { s.fill = p }
        if let v = a["stroke"], let p = Paint.parse(v) { s.stroke = p }
        if let v = a["stroke-width"].flatMap(SVGDrawing.length) { s.strokeWidth = v }
        if let v = a["fill-opacity"].flatMap(Self.unit) { s.fillOpacity = v }
        if let v = a["stroke-opacity"].flatMap(Self.unit) { s.strokeOpacity = v }
        s.opacity = a["opacity"].flatMap(Self.unit) ?? 1
        if let v = a["fill-rule"] { s.evenOdd = v == "evenodd" }
        switch a["stroke-linecap"] {
        case "round": s.lineCap = .round
        case "square": s.lineCap = .square
        case "butt": s.lineCap = .butt
        default: break
        }
        switch a["stroke-linejoin"] {
        case "round": s.lineJoin = .round
        case "bevel": s.lineJoin = .bevel
        case "miter": s.lineJoin = .miter
        default: break
        }
        if let v = a["stroke-miterlimit"].flatMap({ Double($0) }) { s.miterLimit = CGFloat(v) }
        if a["display"] == "none" || a["visibility"] == "hidden" { s.display = false }
        return s
    }

    private static func unit(_ raw: String) -> CGFloat? {
        let t = raw.trimmingCharacters(in: .whitespaces)
        if t.hasSuffix("%") { return Double(t.dropLast()).map { CGFloat($0) / 100 } }
        return Double(t).map { CGFloat(min(max($0, 0), 1)) }
    }
}

// MARK: Gradients

nonisolated fileprivate struct Gradient: Sendable {
    var radial: Bool
    var attributes: [String: String]
    var stops: [(CGFloat, CGColor)]

    func draw(in context: CGContext, bounds: CGRect, gradients: [String: Gradient]) {
        var stops = stops
        var attributes = attributes
        var link = attributes["xlink:href"] ?? attributes["href"]
        var depth = 0
        while let id = link?.trimmingCharacters(in: CharacterSet(charactersIn: "#")), let parent = gradients[id], depth < 4 {
            if stops.isEmpty { stops = parent.stops }
            attributes = parent.attributes.merging(attributes) { _, own in own }
            link = parent.attributes["xlink:href"] ?? parent.attributes["href"]
            depth += 1
        }
        guard !stops.isEmpty else { return }
        if stops.count == 1 {
            context.setFillColor(stops[0].1)
            context.fill(bounds)
            return
        }
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
            colors: stops.map(\.1) as CFArray,
            locations: stops.map(\.0)
        ) else { return }
        let userSpace = attributes["gradientUnits"] == "userSpaceOnUse"
        func v(_ key: String, _ fallback: CGFloat) -> CGFloat {
            guard let raw = attributes[key]?.trimmingCharacters(in: .whitespaces) else { return fallback }
            if raw.hasSuffix("%") { return CGFloat(Double(raw.dropLast()) ?? 0) / 100 }
            return SVGDrawing.length(raw) ?? fallback
        }
        context.saveGState()
        if !userSpace {
            context.translateBy(x: bounds.minX, y: bounds.minY)
            context.scaleBy(x: bounds.width, y: bounds.height)
        }
        if let t = attributes["gradientTransform"] { context.concatenate(SVGDrawing.transform(t)) }
        let options: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        if radial {
            let cx = v("cx", 0.5), cy = v("cy", 0.5), r = v("r", 0.5)
            context.drawRadialGradient(
                gradient,
                startCenter: CGPoint(x: v("fx", cx), y: v("fy", cy)), startRadius: 0,
                endCenter: CGPoint(x: cx, y: cy), endRadius: r, options: options
            )
        } else {
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: v("x1", 0), y: v("y1", 0)),
                end: CGPoint(x: v("x2", 1), y: v("y2", 0)),
                options: options
            )
        }
        context.restoreGState()
    }
}

// MARK: Parser

nonisolated fileprivate final class Reader: NSObject, XMLParserDelegate {
    private static let shapes: Set<String> = ["path", "rect", "circle", "ellipse", "line", "polyline", "polygon"]
    private static let containers: Set<String> = ["svg", "g", "a"]
    private static let ignored: Set<String> = ["title", "desc", "metadata", "defs"]

    var root: Node?
    var gradients: [String: Gradient] = [:]
    var unsupported = false
    private var stack: [Node] = []
    private var gradient: (id: String, value: Gradient)?
    private var skipDepth = 0
    private var defsDepth = 0

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        let local = name.split(separator: ":").last.map(String.init) ?? name
        if skipDepth > 0 {
            skipDepth += 1
            return
        }
        switch local {
        case "linearGradient", "radialGradient":
            gradient = (attributes["id"] ?? "", Gradient(radial: local == "radialGradient", attributes: attributes, stops: []))
        case "stop":
            guard var g = gradient else { return }
            let node = Node(name: local, attributes: attributes)
            var offset = SVGDrawing.length(node.attributes["offset"]?.replacingOccurrences(of: "%", with: "") ?? "0") ?? 0
            if node.attributes["offset"]?.hasSuffix("%") == true { offset /= 100 }
            let base = SVGDrawing.color(node.attributes["stop-color"] ?? "black") ?? CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
            let alpha = CGFloat(Double(node.attributes["stop-opacity"] ?? "1") ?? 1)
            g.value.stops.append((min(max(offset, g.value.stops.last?.0 ?? 0), 1), base.copy(alpha: base.alpha * alpha) ?? base))
            gradient = g
        case "defs":
            defsDepth += 1
        case "title", "desc", "metadata":
            skipDepth = 1
        default:
            if Self.containers.contains(local) || Self.shapes.contains(local) {
                guard defsDepth == 0 else {
                    skipDepth = 1
                    return
                }
                let node = Node(name: local, attributes: attributes)
                if let parent = stack.last { parent.children.append(node) } else if root == nil, local == "svg" { root = node }
                stack.append(node)
            } else {
                unsupported = true
                skipDepth = 1
            }
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let local = name.split(separator: ":").last.map(String.init) ?? name
        if skipDepth > 0 {
            skipDepth -= 1
            return
        }
        switch local {
        case "linearGradient", "radialGradient":
            if let g = gradient, !g.id.isEmpty { gradients[g.id] = g.value }
            gradient = nil
        case "stop": break
        case "defs": defsDepth -= 1
        default:
            if Self.containers.contains(local) || Self.shapes.contains(local) { _ = stack.popLast() }
        }
    }
}

// MARK: Path data

nonisolated fileprivate struct NumberScanner {
    private let chars: [UInt8]
    private var i = 0

    init(_ text: String) { chars = Array(text.utf8) }

    mutating func skipSeparators() {
        while i < chars.count, chars[i] == 32 || chars[i] == 9 || chars[i] == 10 || chars[i] == 13 || chars[i] == 44 { i += 1 }
    }

    var atCommand: Bool {
        var j = i
        while j < chars.count, chars[j] == 32 || chars[j] == 9 || chars[j] == 10 || chars[j] == 13 || chars[j] == 44 { j += 1 }
        guard j < chars.count else { return true }
        let c = chars[j]
        return !(c == 43 || c == 45 || c == 46 || (c >= 48 && c <= 57))
    }

    mutating func command() -> UInt8? {
        skipSeparators()
        guard i < chars.count else { return nil }
        let c = chars[i]
        i += 1
        return c
    }

    /// An arc flag: one digit, with or without a separator after it.
    mutating func flag() -> Bool? {
        skipSeparators()
        guard i < chars.count, chars[i] == 48 || chars[i] == 49 else { return nil }
        defer { i += 1 }
        return chars[i] == 49
    }

    mutating func next() -> CGFloat? {
        skipSeparators()
        let start = i
        if i < chars.count, chars[i] == 43 || chars[i] == 45 { i += 1 }
        var digits = false, dot = false
        while i < chars.count {
            let c = chars[i]
            if c >= 48 && c <= 57 { digits = true; i += 1 } else if c == 46, !dot { dot = true; i += 1 } else { break }
        }
        if digits, i < chars.count, chars[i] == 101 || chars[i] == 69 {
            var j = i + 1
            if j < chars.count, chars[j] == 43 || chars[j] == 45 { j += 1 }
            if j < chars.count, chars[j] >= 48 && chars[j] <= 57 {
                i = j
                while i < chars.count, chars[i] >= 48 && chars[i] <= 57 { i += 1 }
            }
        }
        guard digits, let v = Double(String(decoding: chars[start..<i], as: UTF8.self)) else {
            i = start
            return nil
        }
        return CGFloat(v)
    }
}

nonisolated fileprivate enum PathData {
    static func parse(_ d: String) -> CGPath? {
        var s = NumberScanner(d)
        let path = CGMutablePath()
        var current = CGPoint.zero, start = CGPoint.zero
        var lastControl: CGPoint?
        var lastCommand: UInt8 = 0
        while let raw = s.command() {
            var cmd = raw
            let upper = cmd & ~0x20
            guard "MLHVCSQTAZ".utf8.contains(upper) else { return nil }
            repeat {
                let rel = cmd >= 97
                func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { rel ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y) }
                switch upper {
                case 77:
                    guard let x = s.next(), let y = s.next() else { return path }
                    current = pt(x, y)
                    start = current
                    path.move(to: current)
                    lastControl = nil
                    cmd = rel ? 108 : 76
                case 76:
                    guard let x = s.next(), let y = s.next() else { return path }
                    current = pt(x, y)
                    path.addLine(to: current)
                    lastControl = nil
                case 72:
                    guard let x = s.next() else { return path }
                    current = CGPoint(x: rel ? current.x + x : x, y: current.y)
                    path.addLine(to: current)
                    lastControl = nil
                case 86:
                    guard let y = s.next() else { return path }
                    current = CGPoint(x: current.x, y: rel ? current.y + y : y)
                    path.addLine(to: current)
                    lastControl = nil
                case 67:
                    guard let x1 = s.next(), let y1 = s.next(), let x2 = s.next(), let y2 = s.next(), let x = s.next(), let y = s.next() else { return path }
                    let c1 = pt(x1, y1), c2 = pt(x2, y2), end = pt(x, y)
                    path.addCurve(to: end, control1: c1, control2: c2)
                    lastControl = c2
                    current = end
                case 83:
                    guard let x2 = s.next(), let y2 = s.next(), let x = s.next(), let y = s.next() else { return path }
                    let c1 = (lastCommand == 67 || lastCommand == 83) && lastControl != nil
                        ? CGPoint(x: 2 * current.x - lastControl!.x, y: 2 * current.y - lastControl!.y) : current
                    let c2 = pt(x2, y2), end = pt(x, y)
                    path.addCurve(to: end, control1: c1, control2: c2)
                    lastControl = c2
                    current = end
                case 81:
                    guard let x1 = s.next(), let y1 = s.next(), let x = s.next(), let y = s.next() else { return path }
                    let c = pt(x1, y1), end = pt(x, y)
                    path.addQuadCurve(to: end, control: c)
                    lastControl = c
                    current = end
                case 84:
                    guard let x = s.next(), let y = s.next() else { return path }
                    let c = (lastCommand == 81 || lastCommand == 84) && lastControl != nil
                        ? CGPoint(x: 2 * current.x - lastControl!.x, y: 2 * current.y - lastControl!.y) : current
                    let end = pt(x, y)
                    path.addQuadCurve(to: end, control: c)
                    lastControl = c
                    current = end
                case 65:
                    guard let rx = s.next(), let ry = s.next(), let rot = s.next(), let large = s.flag(), let sweep = s.flag(),
                          let x = s.next(), let y = s.next() else { return path }
                    let end = pt(x, y)
                    arc(path, from: current, to: end, rx: abs(rx), ry: abs(ry), angle: rot, large: large, sweep: sweep)
                    current = end
                    lastControl = nil
                case 90:
                    path.closeSubpath()
                    current = start
                    lastControl = nil
                default:
                    return nil
                }
                lastCommand = upper
            } while upper != 90 && !s.atCommand
        }
        return path
    }

    /// SVG's endpoint arc, as cubic curves (SVG 1.1 implementation notes, F.6).
    private static func arc(_ path: CGMutablePath, from p0: CGPoint, to p1: CGPoint, rx inRx: CGFloat, ry inRy: CGFloat, angle: CGFloat, large: Bool, sweep: Bool) {
        guard p0 != p1 else { return }
        guard inRx > 0, inRy > 0 else {
            path.addLine(to: p1)
            return
        }
        var rx = inRx, ry = inRy
        let phi = angle * .pi / 180
        let cosP = cos(phi), sinP = sin(phi)
        let dx = (p0.x - p1.x) / 2, dy = (p0.y - p1.y) / 2
        let x1 = cosP * dx + sinP * dy
        let y1 = -sinP * dx + cosP * dy
        let lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
        if lambda > 1 {
            rx *= sqrt(lambda)
            ry *= sqrt(lambda)
        }
        let num = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
        let den = rx * rx * y1 * y1 + ry * ry * x1 * x1
        var coef = sqrt(max(0, num / den))
        if large == sweep { coef = -coef }
        let cx1 = coef * rx * y1 / ry
        let cy1 = -coef * ry * x1 / rx
        let cx = cosP * cx1 - sinP * cy1 + (p0.x + p1.x) / 2
        let cy = sinP * cx1 + cosP * cy1 + (p0.y + p1.y) / 2
        func angleOf(_ ux: CGFloat, _ uy: CGFloat, _ vx: CGFloat, _ vy: CGFloat) -> CGFloat {
            let a = atan2(ux * vy - uy * vx, ux * vx + uy * vy)
            return a
        }
        let theta1 = angleOf(1, 0, (x1 - cx1) / rx, (y1 - cy1) / ry)
        var delta = angleOf((x1 - cx1) / rx, (y1 - cy1) / ry, (-x1 - cx1) / rx, (-y1 - cy1) / ry)
        if !sweep, delta > 0 { delta -= 2 * .pi }
        if sweep, delta < 0 { delta += 2 * .pi }
        let segments = max(1, Int(ceil(abs(delta) / (.pi / 2))))
        let step = delta / CGFloat(segments)
        let k = 4 / 3 * tan(step / 4)
        func point(_ t: CGFloat) -> CGPoint {
            CGPoint(x: cx + rx * cos(t) * cosP - ry * sin(t) * sinP, y: cy + rx * cos(t) * sinP + ry * sin(t) * cosP)
        }
        func derivative(_ t: CGFloat) -> CGPoint {
            CGPoint(x: -rx * sin(t) * cosP - ry * cos(t) * sinP, y: -rx * sin(t) * sinP + ry * cos(t) * cosP)
        }
        var t = theta1
        for i in 0..<segments {
            let t2 = t + step
            let a = point(t), b = i == segments - 1 ? p1 : point(t2)
            let da = derivative(t), db = derivative(t2)
            path.addCurve(
                to: b,
                control1: CGPoint(x: a.x + k * da.x, y: a.y + k * da.y),
                control2: CGPoint(x: b.x - k * db.x, y: b.y - k * db.y)
            )
            t = t2
        }
    }
}
