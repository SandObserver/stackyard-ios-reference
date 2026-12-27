import SwiftUI

struct DashboardSwitchWidget: View {
    let item: Item

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL

    fileprivate static let side: CGFloat = 170
    private static let railTop: CGFloat = 50
    private static let railBottom: CGFloat = 79

    private var small: Bool { item.widgetSize == .small }
    private var width: CGFloat { small ? Self.side : 360 }
    private var padX: CGFloat { small ? 16 : 18 }
    private var capacity: Int { small ? 2 : 5 }

    private var slots: [KeychainSlot] {
        let rows = item.raw[path: ["widgetConfig", "keychains"]]?.arrayValue ?? []
        var seen: Set<String> = []
        var out: [KeychainSlot] = []
        for row in rows {
            if out.count >= capacity { break }
            guard let fields = row.objectValue,
                  let href = KeychainModel.normalizeURL(fields["url"]?.stringValue ?? ""),
                  !seen.contains(href)
            else { continue }
            seen.insert(href)
            let colorID = fields["color"]?.stringValue ?? ""
            let color = KeychainModel.palette.first { $0.id == colorID }
                ?? KeychainModel.palette[KeychainModel.deriveColorIndex(href)]
            let name = (fields["name"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            out.append(KeychainSlot(
                index: out.count,
                name: name.isEmpty ? KeychainModel.hostLabel(href) : name,
                href: href,
                color: color.hex,
                parts: KeychainModel.deriveParts(href)
            ))
        }
        return out
    }

    private var dark: Bool { colorScheme == .dark }

    var body: some View {
        let slots = slots
        let width = width
        let innerW = width - 2 * padX
        let cellW = slots.isEmpty ? innerW : innerW / CGFloat(slots.count)
        ZStack(alignment: .topLeading) {
            rail
            if slots.isEmpty {
                Text(WidgetText.t("dashboard-switch", "ui.empty"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(dark ? Color.white.opacity(0.6) : Color.black.opacity(0.62))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .frame(width: width, height: Self.side)
            }
            ForEach(slots) { slot in
                Button {
                    if let url = URL(string: slot.href) { openURL(url) }
                } label: {
                    Color.clear
                        .frame(width: cellW, height: Self.side)
                        .contentShape(Rectangle())
                }
                .buttonStyle(KeychainButtonStyle(slot: slot, cellW: cellW, dark: dark))
                .accessibilityLabel(WidgetText.t("dashboard-switch", "ui.switchTo", ["name": slot.name]))
                .offset(x: padX + cellW * CGFloat(slot.index))
            }
        }
        .frame(width: width, height: Self.side, alignment: .topLeading)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(WidgetText.t("dashboard-switch", "ui.switcher"))
    }

    private var rail: some View {
        let height = Self.railBottom - Self.railTop
        let shape = RoundedRectangle(cornerRadius: height / 2, style: .circular)
        return shape
            .fill(dark ? Color.white.opacity(0.07) : Color.black.opacity(0.07))
            .overlay(shape.strokeBorder(dark ? Color.white.opacity(0.10) : Color.black.opacity(0.14), lineWidth: 1).padding(-0.5))
            .frame(width: width - 16, height: height)
            .offset(x: 8, y: Self.railTop)
            .accessibilityHidden(true)
    }
}

private struct KeychainSlot: Identifiable {
    let index: Int
    let name: String
    let href: String
    let color: UInt32
    let parts: [String]
    var id: Int { index }
}

private struct KeychainButtonStyle: ButtonStyle {
    let slot: KeychainSlot
    let cellW: CGFloat
    let dark: Bool

    func makeBody(configuration: Configuration) -> some View {
        KeychainCell(slot: slot, cellW: cellW, dark: dark, pressed: configuration.isPressed)
            .background(configuration.label)
    }
}

private struct KeychainCell: View {
    let slot: KeychainSlot
    let cellW: CGFloat
    let dark: Bool
    let pressed: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let side = DashboardSwitchWidget.side
    private static let nameBaseline: CGFloat = 31
    private static let bodyCY: CGFloat = 63
    private static let bodyR: CGFloat = 13
    private static let tabTop: CGFloat = 74
    private static let tabBottom: CGFloat = 81
    private static let ringCY: CGFloat = 87
    private static let ringR: CGFloat = 9
    private static let pivotY: CGFloat = ringCY + ringR
    private static let keyHeight: CGFloat = 60
    private static let chainAnchorY: CGFloat = 110

    private static let ringColor = rgb(0xD3D7DE)
    private static let ringInner = rgb(0x8E8E93)
    private static let rimColor = rgb(0xD7DBE1)

    private var cx: CGFloat { cellW / 2 }

    private var nameColor: Color {
        if pressed { return dark ? .white : .black }
        return dark ? Self.rgb(0xD6D6DB) : Self.rgb(0x3A3A3C)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Text(slot.name)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(nameColor)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: cellW - 6)
                .environment(\.layoutDirection, KeychainModel.textDirection(slot.name))
                .alignmentGuide(.top) { $0[.firstTextBaseline] }
                .offset(x: 3, y: Self.nameBaseline)

            chain
                .scaleEffect(pressed ? 1.07 : 1, anchor: UnitPoint(x: 0.5, y: Self.chainAnchorY / Self.side))
                .shadow(
                    color: .black.opacity(pressed ? (dark ? 0.5 : 0.175) : 0),
                    radius: 2,
                    x: 0,
                    y: 3
                )
        }
        .frame(width: cellW, height: Self.side, alignment: .topLeading)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.14), value: pressed)
        .accessibilityHidden(true)
    }

    private var chain: some View {
        let fill = Self.rgb(slot.color)
        let count = slot.parts.count
        return ZStack(alignment: .topLeading) {
            Path { p in
                p.addEllipse(in: CGRect(x: cx - Self.ringR, y: Self.ringCY - Self.ringR, width: 2 * Self.ringR, height: 2 * Self.ringR))
            }
            .stroke(Self.ringColor, lineWidth: 2.4)
            Path { p in
                let r = Self.ringR - 1.5
                p.addEllipse(in: CGRect(x: cx - r, y: Self.ringCY - r, width: 2 * r, height: 2 * r))
            }
            .stroke(Self.ringInner, lineWidth: 0.7)

            Path(
                roundedRect: CGRect(x: cx - 3.2, y: Self.tabTop, width: 6.4, height: Self.tabBottom - Self.tabTop),
                cornerRadius: 3.2,
                style: .circular
            )
            .fill(fill)
            Path { p in
                p.addEllipse(in: CGRect(x: cx - Self.bodyR, y: Self.bodyCY - Self.bodyR, width: 2 * Self.bodyR, height: 2 * Self.bodyR))
            }
            .fill(fill)

            ForEach(Array(slot.parts.enumerated()), id: \.offset) { k, part in
                if let meta = KeychainModel.meta[part] {
                    key(part, meta: meta, fan: (Double(k) - Double(count - 1) / 2) * 10)
                }
            }

            Path { p in
                p.addArc(center: CGPoint(x: cx, y: Self.ringCY), radius: Self.ringR, startAngle: .degrees(90), endAngle: .degrees(250), clockwise: false)
            }
            .stroke(Self.ringColor, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
            Path { p in
                p.addArc(center: CGPoint(x: cx, y: Self.ringCY), radius: Self.ringR - 1.5, startAngle: .degrees(90), endAngle: .degrees(250), clockwise: false)
            }
            .stroke(Self.ringInner, lineWidth: 0.7)
        }
        .frame(width: cellW, height: Self.side, alignment: .topLeading)
    }

    private func key(_ part: String, meta: KeyArt, fan: Double) -> some View {
        let scale = Self.keyHeight / meta.h
        let width = meta.w * scale
        let tx = cx - meta.hx * meta.w * scale
        let ty = Self.pivotY - meta.hy * meta.h * scale
        let rim = 0.55 * scale
        let image = Image("switch-\(part)").resizable().interpolation(.high)
        let offsets: [CGSize] = [
            CGSize(width: rim, height: 0), CGSize(width: -rim, height: 0),
            CGSize(width: 0, height: rim), CGSize(width: 0, height: -rim),
            CGSize(width: rim * 0.707, height: rim * 0.707), CGSize(width: -rim * 0.707, height: rim * 0.707),
            CGSize(width: rim * 0.707, height: -rim * 0.707), CGSize(width: -rim * 0.707, height: -rim * 0.707),
        ]
        return ZStack {
            ZStack {
                ForEach(offsets.indices, id: \.self) { i in
                    image.renderingMode(.template).foregroundStyle(Self.rimColor).offset(offsets[i])
                }
            }
            .compositingGroup()
            .opacity(0.85)
            image
        }
        .frame(width: width, height: Self.keyHeight)
        .position(x: tx + width / 2, y: ty + Self.keyHeight / 2)
        .frame(width: cellW, height: Self.side)
        .rotationEffect(.degrees(fan), anchor: UnitPoint(x: cx / cellW, y: Self.pivotY / Self.side))
        .shadow(color: .black.opacity(0.5), radius: 0.5, x: 0.5, y: 1)
    }

    nonisolated private static func rgb(_ hex: UInt32) -> Color {
        Color(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

private struct KeyArt {
    let w: CGFloat
    let h: CGFloat
    let hx: CGFloat
    let hy: CGFloat
}

private enum KeychainModel {
    struct Swatch {
        let id: String
        let hex: UInt32
    }

    static let palette: [Swatch] = [
        Swatch(id: "teal", hex: 0x14B8C6),
        Swatch(id: "cyan", hex: 0x22C1D6),
        Swatch(id: "orange", hex: 0xEF8A2B),
        Swatch(id: "pink", hex: 0xF5325B),
        Swatch(id: "purple", hex: 0x7C5CFF),
        Swatch(id: "green", hex: 0x2FBF71),
        Swatch(id: "yellow", hex: 0xF4C430),
        Swatch(id: "blue", hex: 0x2F6DF4),
    ]

    static let keyStyles: [(id: String, metal: String)] = [
        ("silver-key-a", "silver"),
        ("silver-key-d", "silver"),
        ("gold-key-solid", "gold"),
        ("gold-key-open", "gold"),
        ("black-key-a", "black"),
        ("black-key-round", "black"),
        ("skeleton-brass", "brass"),
    ]

    static let extraStyles = ["ring-disc", "tag-dog-gray", "tag-long-black", "tag-rect-silver", "strap-blue"]

    static let meta: [String: KeyArt] = [
        "silver-key-a": KeyArt(w: 64, h: 150, hx: 0.490, hy: 0.098),
        "gold-key-solid": KeyArt(w: 65, h: 150, hx: 0.489, hy: 0.090),
        "black-key-a": KeyArt(w: 65, h: 150, hx: 0.491, hy: 0.105),
        "black-key-round": KeyArt(w: 64, h: 150, hx: 0.493, hy: 0.108),
        "skeleton-brass": KeyArt(w: 57, h: 150, hx: 0.490, hy: 0.140),
        "silver-key-d": KeyArt(w: 66, h: 150, hx: 0.490, hy: 0.103),
        "gold-key-open": KeyArt(w: 66, h: 150, hx: 0.496, hy: 0.112),
        "tag-rect-silver": KeyArt(w: 58, h: 150, hx: 0.483, hy: 0.083),
        "tag-long-black": KeyArt(w: 68, h: 150, hx: 0.495, hy: 0.110),
        "ring-disc": KeyArt(w: 84, h: 150, hx: 0.501, hy: 0.204),
        "strap-blue": KeyArt(w: 35, h: 150, hx: 0.500, hy: 0.110),
        "tag-dog-gray": KeyArt(w: 66, h: 150, hx: 0.491, hy: 0.108),
    ]

    static func hash(_ s: String) -> UInt32 {
        var h: UInt32 = 0x811C9DC5
        for unit in s.utf16 {
            h ^= UInt32(unit)
            h = h &* 0x0100_0193
        }
        return h
    }

    struct Mulberry32 {
        var a: UInt32

        mutating func next() -> Double {
            a = a &+ 0x6D2B_79F5
            var t = (a ^ (a >> 15)) &* (1 | a)
            t = (t &+ ((t ^ (t >> 7)) &* (61 | t))) ^ t
            return Double(t ^ (t >> 14)) / 4_294_967_296
        }
    }

    static func shuffled<T>(_ rng: inout Mulberry32, _ catalog: [T]) -> [T] {
        var pool = catalog
        var i = pool.count - 1
        while i > 0 {
            let j = Int((rng.next() * Double(i + 1)).rounded(.down))
            pool.swapAt(i, j)
            i -= 1
        }
        return pool
    }

    static func deriveColorIndex(_ href: String) -> Int {
        var rng = Mulberry32(a: hash(href) ^ 0x9E37_79B9)
        return Int((rng.next() * Double(palette.count)).rounded(.down))
    }

    static func deriveParts(_ href: String) -> [String] {
        var rng = Mulberry32(a: hash(href))
        let numKeys = 1 + Int((rng.next() * 3).rounded(.down))
        let order = shuffled(&rng, keyStyles)
        var keys: [String] = []
        var metals: Set<String> = []
        for style in order where keys.count < numKeys && !metals.contains(style.metal) {
            keys.append(style.id)
            metals.insert(style.metal)
        }
        for style in order where keys.count < numKeys && !keys.contains(style.id) {
            keys.append(style.id)
        }
        if rng.next() < 0.45, let extra = shuffled(&rng, extraStyles).first {
            keys.append(extra)
        }
        return keys
    }

    static func normalizeURL(_ raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        let hasScheme = s.range(of: "^[a-zA-Z][a-zA-Z0-9+.-]*://", options: .regularExpression) != nil
        guard let parts = URLComponents(string: hasScheme ? s : "http://" + s),
              let scheme = parts.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let rawHost = parts.host, !rawHost.isEmpty
        else { return nil }
        let host = rawHost.contains(":") ? "[\(rawHost.lowercased())]" : rawHost.lowercased()
        var port = parts.port.map { ":\($0)" } ?? ""
        if (scheme == "http" && parts.port == 80) || (scheme == "https" && parts.port == 443) { port = "" }
        var path = parts.percentEncodedPath
        if path == "/" {
            path = ""
        } else if path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        let query = parts.percentEncodedQuery.flatMap { $0.isEmpty ? nil : "?" + $0 } ?? ""
        let fragment = parts.percentEncodedFragment.flatMap { $0.isEmpty ? nil : "#" + $0 } ?? ""
        return "\(scheme)://\(host)\(port)\(path)\(query)\(fragment)"
    }

    static func textDirection(_ text: String) -> LayoutDirection {
        let letter = text.unicodeScalars.first { scalar in
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: true
            default: false
            }
        }
        switch letter?.value ?? 0 {
        case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF, 0x10E60...0x10E7F, 0x1EE00...0x1EEFF: return .rightToLeft
        default: return .leftToRight
        }
    }

    static func hostLabel(_ href: String) -> String {
        guard let parts = URLComponents(string: href), let host = parts.host else { return href }
        return parts.port.map { "\(host):\($0)" } ?? host
    }
}
