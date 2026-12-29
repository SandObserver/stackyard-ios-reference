import SwiftUI

struct DNSWidget: View {
    let item: Item

    @Environment(\.layoutDirection) private var direction
    @Environment(\.serverClient) private var client
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(PrefKey.demoWidgetData) private var demoWidgetData = false

    private struct Segment: Identifiable {
        let id: String
        let label: String
        let value: Int
        let color: UInt32
    }

    @State private var live: DNSStats?
    @State private var failure: WidgetFailure?
    @GestureState private var touch: CGPoint?
    @State private var hover: CGPoint?

    private var demo: Bool { live == nil && (client == nil || demoWidgetData) }
    private var loading: Bool { live == nil && !demo && failure == nil }
    private var shownFailure: WidgetFailure? { demo ? nil : failure }

    private var total: Int { live?.num_dns_queries ?? 49_000 }
    private var blocked: Int {
        guard let live else { return Int((Double(total) * 0.19).rounded()) }
        return live.num_blocked_filtering + (live.num_replaced_safebrowsing ?? 0) + (live.num_replaced_parental ?? 0)
    }
    private var cached: Int { live.map { $0.num_cached ?? 0 } ?? Int((Double(total) * 0.31).rounded()) }
    private var link: String {
        if let l = live?.link, !l.isEmpty { return l }
        return item.raw[path: ["widgetConfig", "dnsHref"]]?.stringValue ?? ""
    }
    private var allowed: Int { max(0, total - blocked - cached) }
    private var percent: Int { total > 0 ? Int((Double(blocked) / Double(total) * 100).rounded()) : 0 }

    private static let blockedRed: UInt32 = 0xFF4245

    private var segments: [Segment] {
        [
            Segment(id: "allowed", label: WidgetText.t("dns", "ui.allowed"), value: allowed, color: 0x30D158),
            Segment(id: "cached", label: WidgetText.t("dns", "ui.cached"), value: cached, color: 0x0091FF),
            Segment(id: "blocked", label: WidgetText.t("dns", "ui.blocked"), value: blocked, color: Self.blockedRed),
        ].filter { $0.value > 0 }
    }

    private var rtl: Bool { direction == .rightToLeft }

    private var selected: Int? {
        guard !loading, let p = touch ?? hover else { return nil }
        return Self.pick(p, size: CGSize(width: Self.innerWidth, height: Self.flowHeight), values: segments.map(\.value))
    }

    private var selectedSegment: Segment? { selected.map { segments[$0] } }

    private var headline: String {
        if let s = selectedSegment { return Self.short(s.value) }
        return (Double(percent) / 100).formatted(.percent.precision(.fractionLength(0)).locale(AppLanguage.numberLocale))
    }

    private var headlineInk: Color {
        hex(readableInk(selectedSegment?.color ?? Self.blockedRed, min: 3, light: colorScheme == .light))
    }

    private var ease: Animation? { reduceMotion ? nil : .timingCurve(0.25, 0.1, 0.25, 1, duration: 0.15) }

    /// The web's fmt: k and M stay Latin symbols, the digits follow the language.
    private static func short(_ n: Int) -> String {
        if n >= 1_000_000 { return WidgetText.number((Double(n) / 1_000_000 * 100).rounded() / 100) + "M" }
        if n >= 1_000 { return WidgetText.number((Double(n) / 1_000 * 10).rounded() / 10) + "k" }
        return WidgetText.number(n)
    }

    private var summary: String {
        let counts: [String: Any] = [
            "pct": WidgetText.number(percent), "total": Self.short(total),
            "allowed": Self.short(allowed), "cached": Self.short(cached), "blocked": Self.short(blocked),
        ]
        let hasCached = live == nil || live?.num_cached != nil
        return WidgetText.t("dns", hasCached ? "ui.summary" : "ui.summaryUncached", counts)
    }

    private var inkSecondary: Color { .accessibleSecondary }

    private var sourceColor: Color { Color(.label) }

    private static let side: CGFloat = 170
    private static let padTop: CGFloat = 16
    private static let padX: CGFloat = 16
    private static let padBottom: CGFloat = 14
    private static let pctHeight: CGFloat = 26
    private static let subHeight: CGFloat = 13.1
    private static let legendLine: CGFloat = 13.2
    private static let legendRowGap: CGFloat = 2
    private static let legendRows: CGFloat = 2

    private static var flowTop: CGFloat { padTop + pctHeight + 2 + subHeight + 13 }
    private static var legendHeight: CGFloat { legendRows * legendLine + (legendRows - 1) * legendRowGap }
    private static var legendTop: CGFloat { side - padBottom - legendHeight }
    private static var flowHeight: CGFloat { legendTop - 8 - flowTop }
    private static var innerWidth: CGFloat { side - 2 * padX }

    var body: some View {
        ZStack(alignment: .topLeading) {
            content
                .staleData(shownFailure != nil && live != nil)
                .opacity(shownFailure != nil && live == nil ? 0 : 1)
            if let shownFailure {
                WidgetFailureCaption(failure: shownFailure)
                    .frame(width: Self.innerWidth, alignment: rtl ? .trailing : .leading)
                    .environment(\.layoutDirection, direction)
                    .padding(.bottom, Self.padBottom)
                    .frame(width: Self.side, height: Self.side, alignment: .bottom)
            }
        }
        .frame(width: Self.side, height: Self.side, alignment: .topLeading)
        .environment(\.layoutDirection, .leftToRight)
        .contentShape(.rect)
        .onTapGesture { open() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WidgetText.t("dns", "ui.aria"))
        .accessibilityValue(spokenValue)
        .accessibilityAddTraits(link.isEmpty ? [] : .isLink)
        .accessibilityAction { open() }
        .widgetPoll(item, endpoint: "stats", every: .seconds(30), into: $live, failure: $failure)
        .announcesFailure(shownFailure, loaded: live != nil, name: item.label.isEmpty ? WidgetText.t("dns", "widget.label") : item.label)
    }

    private var spokenValue: String {
        if loading { return String(localized: "Loading") }
        if let shownFailure, live == nil { return shownFailure.line }
        if let shownFailure { return "\(summary) \(shownFailure.line)" }
        return summary
    }

    private func open() {
        if !link.isEmpty, let url = URL(string: link) { openURL(url) }
    }

    private var content: some View {
        ZStack(alignment: .topLeading) {
            Text(headline)
                .font(.system(size: 26, weight: .bold))
                .kerning(-0.52)
                .monospacedDigit()
                .animation(ease) { $0.foregroundStyle(headlineInk) }
                .lineLimit(1)
                .environment(\.layoutDirection, direction)
                .frame(width: Self.innerWidth, height: Self.pctHeight, alignment: rtl ? .trailing : .leading)
                .offset(x: Self.padX, y: Self.padTop)

            Text(selectedSegment?.label ?? WidgetText.t("dns", "ui.queriesBlocked"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(inkSecondary)
                .lineLimit(1)
                .environment(\.layoutDirection, direction)
                .frame(width: Self.innerWidth, height: Self.subHeight, alignment: rtl ? .trailing : .leading)
                .unredacted()
                .offset(x: Self.padX, y: Self.padTop + Self.pctHeight + 2)

            flow
                .frame(width: Self.innerWidth, height: Self.flowHeight)
                .contentShape(.rect)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0)
                        .updating($touch) { value, state, _ in state = value.location }
                )
                .onContinuousHover(coordinateSpace: LocalCoordinateSpace.local) { phase in
                    if case .active(let p) = phase { hover = p } else { hover = nil }
                }
                .offset(x: Self.padX, y: Self.flowTop)

            LegendLayout(hSpacing: 10, vSpacing: Self.legendRowGap, rightToLeft: rtl) {
                ForEach(segments) { segment in
                    HStack(spacing: 4) {
                        Circle()
                            .fill(hex(segment.color))
                            .frame(width: 6, height: 6)
                        Text(segment.label)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(inkSecondary)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .frame(height: Self.legendLine)
                    .environment(\.layoutDirection, direction)
                }
            }
            .frame(width: Self.innerWidth, alignment: .leading)
            .offset(x: Self.padX, y: Self.legendTop)
            .opacity(loading ? 0 : 1)
        }
        .frame(width: Self.side, height: Self.side, alignment: .topLeading)
        .redacted(reason: loading ? .placeholder : [])
    }

    private var flow: some View {
        let ph = loading
        let grey = Color.secondary.opacity(0.3)
        let values = ph ? [6, 3, 2] : segments.map(\.value)
        let colors = ph ? [grey, grey, grey] : segments.map { hex($0.color) }
        let source = ph ? grey : sourceColor
        let geo = Self.layout(values)
        let sel = ph ? nil : selected
        return ZStack {
            ForEach(geo.indices, id: \.self) { i in
                FlowShape(path: Self.ribbon(x0: Self.nodeW, c0: geo[i].sy, x1: Self.viewW - Self.nodeW, c1: geo[i].ty, t: geo[i].t))
                    .fill(colors[i].opacity(0.6))
                    .opacity(sel == nil || sel == i ? 1 : 0.3)
                    .animation(ease, value: sel)
            }
            if !geo.isEmpty {
                let tSum = geo.reduce(0) { $0 + $1.t }
                FlowShape(path: Path(roundedRect: CGRect(x: 0, y: (Self.viewH - tSum) / 2, width: Self.nodeW, height: tSum), cornerRadius: 4, style: .circular))
                    .fill(source)
            }
            ForEach(geo.indices, id: \.self) { i in
                let t = geo[i].t
                FlowShape(path: Path(roundedRect: CGRect(x: Self.viewW - Self.nodeW, y: geo[i].ty - t / 2, width: Self.nodeW, height: t), cornerRadius: min(4, t / 2), style: .circular))
                    .fill(colors[i])
            }
        }
    }

    nonisolated private static let viewW: CGFloat = 240
    nonisolated private static let viewH: CGFloat = 120
    nonisolated private static let nodeW: CGFloat = 8
    nonisolated private static let sourceShare: CGFloat = 0.5

    /// Each ribbon's centre at the source (sy) and at its node (ty), and its thickness, in the 240 by 120 view box.
    nonisolated private static func layout(_ values: [Int]) -> [(sy: CGFloat, ty: CGFloat, t: CGFloat)] {
        guard !values.isEmpty else { return [] }
        let sum = CGFloat(values.reduce(0, +))
        let thickness = values.map { max(2, CGFloat($0) / sum * viewH * sourceShare) }
        let tSum = thickness.reduce(0, +)
        let gap = values.count > 1 ? (viewH - tSum) / CGFloat(values.count - 1) : 0
        var sy = (viewH - tSum) / 2
        var ty = values.count > 1 ? 0 : (viewH - tSum) / 2
        var out: [(sy: CGFloat, ty: CGFloat, t: CGFloat)] = []
        for t in thickness {
            out.append((sy: sy + t / 2, ty: ty + t / 2, t: t))
            sy += t
            ty += t + gap
        }
        return out
    }

    nonisolated private static func pick(_ p: CGPoint, size: CGSize, values: [Int]) -> Int? {
        let geo = layout(values)
        guard !geo.isEmpty, size.width > 0, size.height > 0 else { return nil }
        let x = p.x / size.width * viewW
        let y = p.y / size.height * viewH
        let u = min(1, max(0, (x - nodeW) / (viewW - 2 * nodeW)))
        var best = 0
        var bestD = CGFloat.infinity
        for (i, s) in geo.enumerated() {
            let d = abs(s.sy + (s.ty - s.sy) * (3 * u * u - 2 * u * u * u) - y) - s.t / 2
            if d < bestD { bestD = d; best = i }
        }
        return best
    }

    nonisolated private static func ribbon(x0: CGFloat, c0: CGFloat, x1: CGFloat, c1: CGFloat, t: CGFloat) -> Path {
        let h = t / 2
        let cx = x0 + (x1 - x0) * 0.5
        var p = Path()
        p.move(to: CGPoint(x: x0, y: c0 - h))
        p.addCurve(to: CGPoint(x: x1, y: c1 - h), control1: CGPoint(x: cx, y: c0 - h), control2: CGPoint(x: cx, y: c1 - h))
        p.addLine(to: CGPoint(x: x1, y: c1 + h))
        p.addCurve(to: CGPoint(x: x0, y: c0 + h), control1: CGPoint(x: cx, y: c1 + h), control2: CGPoint(x: cx, y: c0 + h))
        p.closeSubpath()
        return p
    }
}

/// A path in the 240 by 120 view box, stretched to the frame like the web's preserveAspectRatio="none".
private struct FlowShape: Shape {
    let path: Path

    func path(in rect: CGRect) -> Path {
        path.applying(CGAffineTransform(scaleX: rect.width / 240, y: rect.height / 120))
    }
}

private func hex(_ v: UInt32) -> Color {
    Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
}

/// The web's readableInk on a solid card: darker on white until min:1; unchanged on the dark card.
private func readableInk(_ v: UInt32, min: Double, light: Bool) -> UInt32 {
    guard light else { return v }
    func lin(_ c: Double) -> Double { let x = c / 255; return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
    func lum(_ c: [Double]) -> Double { 0.2126 * lin(c[0]) + 0.7152 * lin(c[1]) + 0.0722 * lin(c[2]) }
    var rgb = [Double((v >> 16) & 0xFF), Double((v >> 8) & 0xFF), Double(v & 0xFF)]
    var k = 0
    while k < 40 && 1.05 / (lum(rgb) + 0.05) < min {
        rgb = rgb.map { $0 * 0.95 }
        k += 1
    }
    let r = rgb.map { UInt32($0.rounded()) }
    return r[0] << 16 | r[1] << 8 | r[2]
}

private struct LegendLayout: Layout {
    var hSpacing: CGFloat
    var vSpacing: CGFloat
    var rightToLeft = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + CGFloat(max(0, rows.count - 1)) * vSpacing
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(
                    at: CGPoint(x: rightToLeft ? bounds.maxX - (x - bounds.minX) - size.width : x, y: y + (row.height - size.height) / 2),
                    proposal: ProposedViewSize(size)
                )
                x += size.width + hSpacing
            }
            y += row.height + vSpacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + hSpacing + size.width
            if !current.indices.isEmpty && needed > width {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + hSpacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

nonisolated private struct DNSStats: Decodable, Sendable {
    let num_dns_queries: Int
    let num_blocked_filtering: Int
    let num_replaced_safebrowsing: Int?
    let num_replaced_parental: Int?
    let num_cached: Int?
    let link: String?
}
