import SwiftUI

struct DNSWidget: View {
    let item: Item

    @Environment(\.layoutDirection) private var direction
    @Environment(\.serverClient) private var client
    @Environment(\.openURL) private var openURL
    @AppStorage(PrefKey.demoWidgetData) private var demoWidgetData = false

    private struct Segment: Identifiable {
        let id: String
        let label: String
        let value: Int
        let color: Color
    }

    @State private var live: DNSStats?
    @State private var failure: WidgetFailure?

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

    private static let blockedRed = Color(.systemRed)

    private var segments: [Segment] {
        [
            Segment(id: "allowed", label: WidgetText.t("dns", "ui.allowed"), value: allowed, color: Color(.systemGreen)),
            Segment(id: "cached", label: WidgetText.t("dns", "ui.cached"), value: cached, color: Color(.systemBlue)),
            Segment(id: "blocked", label: WidgetText.t("dns", "ui.blocked"), value: blocked, color: Self.blockedRed),
        ].filter { $0.value > 0 }
    }

    private var rtl: Bool { direction == .rightToLeft }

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
            Text((Double(percent) / 100).formatted(.percent.precision(.fractionLength(0)).locale(AppLanguage.numberLocale)))
                .font(.system(size: 26, weight: .bold))
                .kerning(-0.52)
                .monospacedDigit()
                .foregroundStyle(Self.blockedRed)
                .lineLimit(1)
                .environment(\.layoutDirection, direction)
                .frame(width: Self.innerWidth, height: Self.pctHeight, alignment: rtl ? .trailing : .leading)
                .offset(x: Self.padX, y: Self.padTop)

            Text(WidgetText.t("dns", "ui.queriesBlocked"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(inkSecondary)
                .lineLimit(1)
                .environment(\.layoutDirection, direction)
                .frame(width: Self.innerWidth, height: Self.subHeight, alignment: rtl ? .trailing : .leading)
                .unredacted()
                .offset(x: Self.padX, y: Self.padTop + Self.pctHeight + 2)

            flow
                .frame(width: Self.innerWidth, height: Self.flowHeight)
                .offset(x: Self.padX, y: Self.flowTop)

            LegendLayout(hSpacing: 10, vSpacing: Self.legendRowGap, rightToLeft: rtl) {
                ForEach(segments) { segment in
                    HStack(spacing: 4) {
                        Circle()
                            .fill(segment.color)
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
        let segs: [(Int, Color)] = ph
            ? [(6, Color.secondary.opacity(0.3)), (3, Color.secondary.opacity(0.3)), (2, Color.secondary.opacity(0.3))]
            : segments.map { ($0.value, $0.color) }
        let source = ph ? Color.secondary.opacity(0.3) : sourceColor
        return Canvas { context, size in
            Self.drawFlow(in: &context, size: size, segments: segs, source: source)
        }
    }

    nonisolated private static let viewW: CGFloat = 240
    nonisolated private static let viewH: CGFloat = 120
    nonisolated private static let nodeW: CGFloat = 8
    nonisolated private static let sourceShare: CGFloat = 0.5

    nonisolated private static func drawFlow(in context: inout GraphicsContext, size: CGSize, segments: [(Int, Color)], source: Color) {
        guard !segments.isEmpty else { return }
        let scale = CGAffineTransform(scaleX: size.width / viewW, y: size.height / viewH)
        let sum = CGFloat(segments.reduce(0) { $0 + $1.0 })
        let sourceH = viewH * sourceShare
        let thickness = segments.map { max(2, CGFloat($0.0) / sum * sourceH) }
        let tSum = thickness.reduce(0, +)
        let gap = segments.count > 1 ? (viewH - tSum) / CGFloat(segments.count - 1) : 0
        let x0 = nodeW
        let x1 = viewW - nodeW

        var sy = (viewH - tSum) / 2
        var ty = segments.count > 1 ? 0 : (viewH - tSum) / 2
        var nodes: [(Path, Color)] = []
        for (i, segment) in segments.enumerated() {
            let t = thickness[i]
            let link = ribbon(x0: x0, c0: sy + t / 2, x1: x1, c1: ty + t / 2, t: t)
            context.fill(link.applying(scale), with: .color(segment.1.opacity(0.6)))
            let rect = CGRect(x: x1, y: ty, width: nodeW, height: t)
            nodes.append((Path(roundedRect: rect, cornerRadius: min(4, t / 2), style: .circular), segment.1))
            sy += t
            ty += t + gap
        }
        let sourceRect = CGRect(x: 0, y: (viewH - tSum) / 2, width: nodeW, height: tSum)
        context.fill(Path(roundedRect: sourceRect, cornerRadius: 4, style: .circular).applying(scale), with: .color(source))
        for node in nodes {
            context.fill(node.0.applying(scale), with: .color(node.1))
        }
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
