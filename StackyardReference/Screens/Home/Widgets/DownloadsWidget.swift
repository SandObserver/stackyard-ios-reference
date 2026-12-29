import SwiftUI
import UIKit

/// The web's downloads widget: each download is a cardboard box on a belt,
/// taped shut as it completes, under a heading with when everything is done.
struct DownloadsWidget: View {
    let item: Item
    var preset: [String: JSONValue]? = nil
    var now: Date? = nil

    @Environment(\.serverClient) private var client
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @Environment(\.layoutDirection) private var direction
    @AppStorage(PrefKey.demoWidgetData) private var demoWidgetData = false
    @State private var data: DownloadData?
    @State private var failure: WidgetFailure?
    @State private var page = 0
    @State private var leftover: Leftover?

    init(item: Item, preset: [String: JSONValue]? = nil, now: Date? = nil) {
        self.item = item
        self.preset = preset
        self.now = now
        _data = State(initialValue: preset.map(DownloadData.init))
    }

    private var medium: Bool { item.widgetSize != .small }
    private var light: Bool { colorScheme == .light }
    private var leftMode: Bool { item.raw["widgetConfig"]?.objectValue?["headerShows"]?.stringValue == "left" }
    private var rtl: Bool { direction == .rightToLeft }
    private var geom: Geom { Geom(medium: medium, width: HomeLayout.design(of: item.widgetSize).width, rtl: rtl) }
    private var ink: Ink { Ink(light: light) }

    var body: some View {
        let design = HomeLayout.design(of: item.widgetSize)
        let items = data?.items ?? []
        let clock = now ?? Date()
        let head = data.map { heading($0, now: clock) }
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in drawBelt(ctx, width: size.width, left: items.isEmpty ? leftover : nil) }
                    .accessibilityHidden(true)
                Group {
                    if data == nil && failure == nil {
                        ghosts
                    } else if failure == nil || data != nil {
                        belt(items)
                    }
                }
                .staleData(failure != nil && data != nil)
            }
            .environment(\.layoutDirection, .leftToRight)
            header(head)
                .padding(.horizontal, 16)
                .padding(.top, 16)
            if items.count > geom.per { pager(items) }
        }
        .frame(width: design.width, height: design.height, alignment: .topLeading)
        .clipped()
        .contentShape(.rect)
        .onTapGesture { open() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Fmt.t("widget.label"))
        .onAppear { seed() }
        .task(id: "\(client?.baseURL.absoluteString ?? "")|\(demoWidgetData)") { await poll() }
        .announcesFailure(failure, loaded: data != nil, name: item.label.isEmpty ? Fmt.t("widget.label") : item.label)
    }

    // MARK: Header

    private struct Heading {
        var big: String?
        var period: String = ""
        var bigColor: Color?
        var time = false
        var sub: Text
        var spoken: String
    }

    private func heading(_ d: DownloadData, now: Date) -> Heading {
        let s = d.summary
        let sub = { (t: String) in Text(t).foregroundStyle(ink.sub) }
        let say = { (title: String, detail: String) in Fmt.t("ui.sayHeading", ["title": title, "detail": detail]) }
        switch s.kind {
        case "time":
            let problem: (String, Color)? = s.failed > 0 ? (Fmt.t("ui.failedCount", ["count": s.failed]), ink.error)
                : s.stalled > 0 ? (Fmt.t("ui.stalledCount", ["count": s.stalled]), ink.stall) : nil
            var lead: String
            var period = ""
            let rest: String
            if let seconds = s.seconds {
                if leftMode {
                    lead = Fmt.duration(seconds, narrow: false)
                    rest = Fmt.t("ui.untilDone", ["count": s.moving])
                } else {
                    (lead, period) = Fmt.clockParts(now.addingTimeInterval(seconds), now: now)
                    rest = Fmt.t("ui.allDoneAt", ["count": s.moving])
                }
            } else {
                lead = Fmt.t("ui.waiting")
                rest = medium ? Fmt.t("ui.noEstimateYet", ["count": s.moving]) : Fmt.t("ui.noEstimateShort")
            }
            let text: Text
            let shown: String
            if let problem {
                let mark = Text(problem.0).foregroundStyle(problem.1)
                if medium && !rest.isEmpty {
                    let (before, after) = Fmt.joinParts(rest)
                    text = Text("\(sub(before))\(mark)\(sub(after))")
                    shown = Fmt.join(rest, problem.0)
                } else {
                    text = mark
                    shown = problem.0
                }
            } else {
                shown = medium && s.speed > 0 ? Fmt.join(rest, Fmt.speed(s.speed)) : rest
                text = sub(shown)
            }
            let title = period.isEmpty ? lead : "\(lead) \(period)"
            let detail = problem != nil && !medium && !rest.isEmpty ? Fmt.join(rest, shown) : shown
            return Heading(big: lead, period: period, bigColor: ink.run, time: true, sub: text, spoken: detail.isEmpty ? title : say(title, detail))
        case "paused":
            let count = Fmt.finishedToday(d.finished, now: now).count
            let line = count > 0 ? Fmt.t("ui.finishedToday", ["count": count]) : ""
            let title = Fmt.t("ui.paused")
            return Heading(big: title, bigColor: ink.pause, sub: sub(line), spoken: line.isEmpty ? title : say(title, line))
        case "stall", "error":
            let title = s.kind == "error" ? Fmt.t("ui.error") : Fmt.t("ui.stalled")
            let reason = Fmt.reason(s.reason)
            return Heading(big: title, bigColor: s.kind == "error" ? ink.error : ink.stall, sub: sub(reason), spoken: say(title, reason))
        default:
            let (count, last) = Fmt.finishedToday(d.finished, now: now)
            if count == 0 {
                let nothing = Fmt.t("ui.nothing")
                return Heading(big: nil, sub: sub(nothing), spoken: nothing)
            }
            var line = Fmt.t("ui.finishedToday", ["count": count])
            if medium, let last {
                line = Fmt.t("ui.finishedLast", ["count": count, "time": Fmt.clock(last, now: now)])
            }
            let title = Fmt.t("ui.allDone")
            return Heading(big: title, bigColor: ink.done, sub: sub(line), spoken: say(title, line))
        }
    }

    @ViewBuilder private func header(_ h: Heading?) -> some View {
        let size: CGFloat = medium ? 27 : (h?.time == true ? 22 : 24)
        let big = Group {
            if let h, let text = h.big {
                Text("\(text)\(h.period.isEmpty ? Text("") : Text("\u{2009}\(h.period)").font(.system(size: size * 0.55, weight: .semibold)).kerning(0))")
                    .font(.system(size: size, weight: .bold))
                    .kerning(-0.02 * size)
                    .foregroundStyle(h.bigColor ?? ink.text)
                    .lineLimit(1)
                    .minimumScaleFactor(15 / size)
                    .frame(height: size)
            } else if h == nil && failure == nil {
                RoundedRectangle(cornerRadius: 6).fill(ink.placeholder).frame(width: 78, height: 20).frame(height: size)
            }
        }
        let caption = Group {
            if let failure {
                WidgetFailureCaption(failure: failure)
            } else if let h {
                h.sub.font(.system(size: medium ? 13 : 12, weight: .medium)).lineLimit(1)
            } else {
                RoundedRectangle(cornerRadius: 3).fill(ink.placeholder).frame(width: 58, height: 10)
            }
        }
        Group {
            if medium {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    big.fixedSize(horizontal: h?.big != nil, vertical: false).layoutPriority(1)
                    caption
                }
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    if h?.big != nil || (h == nil && failure == nil) { big }
                    caption
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(failure?.line ?? h.map { Fmt.plain($0.spoken) } ?? String(localized: "Loading"))
        .accessibilityAddTraits(.isHeader)
    }

    // MARK: Belt

    private func drawBelt(_ ctx: GraphicsContext, width W: CGFloat, left: Leftover?) {
        let y = geom.belt, bd: CGFloat = 17, bdy: CGFloat = 10
        var top = Path()
        top.addLines([CGPoint(x: -40, y: y), CGPoint(x: W + 10, y: y), CGPoint(x: W + 10 + bd, y: y - bdy), CGPoint(x: -40 + bd, y: y - bdy)])
        top.closeSubpath()
        ctx.fill(top, with: .color(ink.belt))
        ctx.fill(Path(CGRect(x: 0, y: y, width: W, height: 3)), with: .color(ink.beltBack))
        ctx.fill(Path(CGRect(x: 0, y: y, width: W, height: 1)), with: .color(ink.railHi.opacity(0.7)))
        ctx.fill(Path(CGRect(x: 0, y: y + 3, width: W, height: 40)), with: .color(ink.rail))
        if let left { left.draw(ctx, beltY: y, width: W) }
    }

    private var ghosts: some View {
        let bw = geom.box, d = geom.depth, dy = (d * 0.6).rounded()
        return ZStack(alignment: .topLeading) {
            ForEach(Array([CGFloat(62), 54, 60].enumerated()), id: \.offset) { i, h in
                Canvas { ctx, _ in
                    let ox: CGFloat = 0, oy = dy
                    var top = Path()
                    top.addLines([CGPoint(x: ox, y: oy), CGPoint(x: ox + d, y: 0), CGPoint(x: ox + bw + d, y: 0), CGPoint(x: ox + bw, y: oy)])
                    ctx.fill(top, with: .color(ink.ghostTop))
                    var side = Path()
                    side.addLines([CGPoint(x: bw, y: oy), CGPoint(x: bw + d, y: 0), CGPoint(x: bw + d, y: h), CGPoint(x: bw, y: h + oy)])
                    ctx.fill(side, with: .color(ink.ghostSide))
                    ctx.fill(Path(CGRect(x: 0, y: oy, width: bw, height: h)), with: .color(ink.ghostFront))
                    ctx.fill(Path(roundedRect: CGRect(x: 7, y: oy + geom.tape + 6, width: bw - 14, height: min(h - geom.tape - 14, 34)), cornerRadius: 3),
                             with: .color(ink.ghostLabel))
                }
                .frame(width: bw + d, height: h + dy)
                .offset(x: geom.slotX(i), y: geom.belt - 3 - h - dy)
            }
        }
        .accessibilityHidden(true)
    }

    private func belt(_ items: [DownloadData.Download]) -> some View {
        let looks = Look.variations(items)
        let shift = CGFloat(page * geom.per) * geom.box
        return ZStack(alignment: .topLeading) {
            ForEach(Array(items.enumerated()), id: \.element.name) { i, it in
                BoxView(item: it, look: looks[i], geom: geom, ink: ink, reduceMotion: reduceMotion, textDirection: direction)
                    .offset(x: geom.slotX(i))
                    .zIndex(rtl ? Double(items.count - i) : 0)
            }
        }
        .offset(x: rtl ? shift : -shift)
        .animation(reduceMotion ? nil : .timingCurve(0.65, 0, 0.35, 1, duration: 0.75), value: page)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenAll(items))
        .accessibilityAddTraits((data?.link.isEmpty ?? true) ? .isImage : .isLink)
        .accessibilityAction { open() }
    }

    private func spokenAll(_ items: [DownloadData.Download]) -> String {
        let summary = data.map { heading($0, now: now ?? Date()).spoken } ?? ""
        let text = items.isEmpty ? summary : Fmt.t("ui.sayAll", ["heading": summary, "items": Fmt.list(items.prefix(3).map(\.spoken))])
        let linked = !(data?.link.isEmpty ?? true)
        return Fmt.plain(linked ? Fmt.t("ui.openClient", ["text": text]) : text)
    }

    private func pager(_ items: [DownloadData.Download]) -> some View {
        let pages = (items.count + geom.per - 1) / geom.per
        let label = Fmt.t(geom.per > 1 ? "ui.pageGroup" : "ui.pageOf", ["n": page + 1, "total": pages])
        return HStack(spacing: 0) {
            pagerButton(next: false, pages: pages, items: items)
            Text(verbatim: "\(WidgetText.number(page + 1))/\(WidgetText.number(pages))")
                .font(.system(size: 11, weight: .bold))
                .monospacedDigit()
                .frame(minWidth: 22)
                .accessibilityHidden(true)
            pagerButton(next: true, pages: pages, items: items)
        }
        .foregroundStyle(ink.sub)
        .frame(height: 15)
        .background { Capsule().fill(ink.plate) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, 1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private func pagerButton(next: Bool, pages: Int, items: [DownloadData.Download]) -> some View {
        Button {
            page = ((page + (next ? 1 : -1)) % pages + pages) % pages
            let first = page * geom.per
            let said = Fmt.plain(Fmt.list(items[first..<min(items.count, first + geom.per)].map(\.spoken)))
            AccessibilityNotification.Announcement(said).post()
        } label: {
            Chevron()
                .stroke(style: StrokeStyle(lineWidth: 2 * 10 / 24, lineCap: .round, lineJoin: .round))
                .frame(width: 10, height: 10)
                .scaleEffect(x: next != rtl ? -1 : 1)
                .frame(width: 18, height: 15)
                .contentShape(PagerHitArea())
        }
        .buttonStyle(PagerPress())
        .accessibilityLabel(Fmt.t(next ? "ui.next" : "ui.previous"))
    }

    // MARK: Data

    private func open() {
        if let link = data?.link, !link.isEmpty, let url = URL(string: link) { openURL(url) }
    }

    private func seed() {
        guard preset == nil, data == nil, let raw = client?.cache.widget(LaunchCache.key(item.id, nil)), let value = try? JSONDecoder().decode(JSONValue.self, from: raw) else { return }
        if let o = value.objectValue { show(DownloadData(o)) }
    }

    private func poll() async {
        if preset != nil { return }
        guard let client else { show(DownloadData.demo(now: Date())); return }
        var everOk = false
        var fails = 0
        while !Task.isCancelled {
            do throws(ServerError) {
                let raw = try await client.widgetData(id: item.id, endpoint: nil)
                if let o = try? JSONDecoder().decode(JSONValue.self, from: raw).objectValue {
                    show(DownloadData(o))
                    failure = nil
                    everOk = true
                    fails = 0
                }
            } catch {
                fails += 1
                if demoWidgetData {
                    show(DownloadData.demo(now: Date()))
                    failure = nil
                } else if !everOk || fails >= 2 {
                    if data == nil { leftover = Leftover.roll(seed: Int(Date().timeIntervalSince1970)) }
                    failure = WidgetFailure(error)
                }
            }
            await PowerState.poll(.seconds(15))
        }
    }

    private func show(_ d: DownloadData) {
        if d.items.map(\.name) != data?.items.map(\.name) { page = 0 }
        data = d
        leftover = d.items.isEmpty ? Leftover.roll(seed: Int(Date().timeIntervalSince1970)) : nil
        let pages = max(1, (d.items.count + geom.per - 1) / geom.per)
        if page >= pages { page = 0 }
    }
}

private struct PagerPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background { Capsule().fill(Color.gray.opacity(configuration.isPressed ? 0.32 : 0)).frame(width: 18, height: 15) }
    }
}

private struct Chevron: Shape {
    func path(in r: CGRect) -> Path {
        let k = r.width / 24
        var p = Path()
        p.move(to: CGPoint(x: 15 * k, y: 5 * k))
        p.addLine(to: CGPoint(x: 8 * k, y: 12 * k))
        p.addLine(to: CGPoint(x: 15 * k, y: 19 * k))
        return p
    }
}

private func hex(_ v: UInt32, _ a: Double = 1) -> Color {
    Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255, opacity: a)
}

// MARK: Geometry and colours

private struct Geom {
    let medium: Bool
    let width: CGFloat
    let rtl: Bool
    var box: CGFloat { medium ? 104 : 124 }
    var depth: CGFloat { medium ? 10 : 11 }
    var x0: CGFloat { 18 }
    var maxH: CGFloat { 81 }
    var tape: CGFloat { 9 }
    var per: Int { medium ? 3 : 1 }
    var belt: CGFloat { 170 - 19 }
    var flapLift: CGFloat { medium ? 5 : 4.5 }
    func slotX(_ i: Int) -> CGFloat { rtl ? width - x0 - depth - CGFloat(i + 1) * box : x0 + CGFloat(i) * box }
}

private struct PagerHitArea: Shape {
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.midX - 14, y: rect.maxY - 44, width: 28, height: 44))
    }
}

private struct Ink {
    let light: Bool
    var text: Color { .primary }
    var sub: Color { .accessibleSecondary }
    var plate: Color { Color(.secondarySystemGroupedBackground) }
    var run: Color { Color(.systemBlue) }
    var stall: Color { light ? hex(0xB25000) : hex(0xFFD600) }
    var error: Color { light ? hex(0xD70015) : hex(0xFF4245) }
    var done: Color { light ? hex(0x248A3D) : hex(0x30D158) }
    var pause: Color { light ? hex(0x6C6C70) : hex(0x8E8E93) }
    var belt: Color { light ? hex(0x48484A) : hex(0x3A3A3C) }
    var beltBack: Color { light ? hex(0x3A3A3C) : hex(0x2C2C2E) }
    var rail: Color { light ? hex(0xC7C7CC) : hex(0x636366) }
    var railHi: Color { light ? hex(0xE5E5EA) : hex(0x8E8E93) }
    var ghostFront: Color { light ? hex(0xF2F2F7) : hex(0x2C2C2E) }
    var ghostTop: Color { light ? .white : hex(0x3A3A3C) }
    var ghostSide: Color { light ? hex(0xE5E5EA) : hex(0x48484A) }
    var ghostLabel: Color { light ? hex(0xE5E5EA) : hex(0x3A3A3C) }
    var placeholder: Color { light ? .black.opacity(0.08) : .white.opacity(0.1) }
    func state(_ s: String) -> Color {
        switch s {
        case "stall": stall
        case "error": error
        case "pause": pause
        case "done": done
        default: run
        }
    }
}

private struct Look {
    static let tones: [(top: Color, front: Color, side: Color)] = [
        (hex(0xE9BE85), hex(0xD4A062), hex(0xB5823F)),
        (hex(0xD9A96C), hex(0xBE8746), hex(0x9C6A31)),
        (hex(0xF3D3A6), hex(0xE3BB88), hex(0xC49556)),
    ]
    static let ends = ["torn", "cut", "angled", "tab"]

    let tone: Int
    let extra: CGFloat
    let end: String
    let ajar: Bool

    static func hash(_ s: String) -> UInt32 {
        var h: UInt32 = 7
        for c in s.unicodeScalars { h = h &* 31 &+ c.value }
        return h
    }

    /// The web's variations: neighbours never share a shade or a tape ending.
    static func variations(_ items: [DownloadData.Download]) -> [Look] {
        var out: [Look] = []
        for it in items {
            let prev = out.last
            var tone = Int(hash(it.name) % 3)
            if let prev, prev.tone == tone { tone = (tone + 1) % 3 }
            var end = Int(hash(it.name + "e") % 4)
            if let prev, ends[end] == prev.end { end = (end + 1) % 4 }
            let ajar = hash(it.name + "a") % 3 == 0
            out.append(Look(tone: tone, extra: [0, 3, 6][Int(hash(it.name + "h") % 3)], end: ends[end], ajar: ajar))
        }
        return out
    }
}

// MARK: Box

private struct BoxView: View {
    let item: DownloadData.Download
    let look: Look
    let geom: Geom
    let ink: Ink
    let reduceMotion: Bool
    let textDirection: LayoutDirection

    private static let nameFont = UIFont.systemFont(ofSize: 12, weight: .bold)
    private static let detailFont = UIFont.systemFont(ofSize: 11, weight: .semibold)

    /// The label's height as the web lays it out: up to two 13.92 pt name lines and one detail line.
    private var labelHeight: CGFloat {
        let width = geom.box - 14 - 12
        let rect = (breakable as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                                        options: .usesLineFragmentOrigin, attributes: [.font: Self.nameFont], context: nil)
        let lines = min(2, max(1, Int((rect.height / Self.nameFont.lineHeight).rounded())))
        return 5 + CGFloat(lines) * 12 * 1.16 + 2 + Self.detailFont.lineHeight.rounded() + 5
    }

    private var breakable: String { item.name.replacing(/([-._])/) { "\($0.1)\u{200B}" } }

    var body: some View {
        let bw = geom.box, d = geom.depth, dy = (d * 0.6).rounded(), th = geom.tape
        let need = (15 + labelHeight + 8).rounded()
        let h = max(need, min(need + look.extra, geom.maxH))
        let roomy = h + geom.flapLift <= geom.maxH
        let open = roomy && look.ajar && item.state == "run" && item.progress < 0.5
        let tone = Look.tones[look.tone]
        let colour = ink.state(item.state)
        let curve: Animation? = reduceMotion ? nil : .timingCurve(0.3, 0, 0.2, 1, duration: 0.6)
        ZStack(alignment: .topLeading) {
            Canvas { ctx, _ in
                ctx.translateBy(x: 0, y: dy)
                var shadow = Path()
                shadow.addLines([CGPoint(x: 3, y: h + 3), CGPoint(x: 3 + d, y: h - 1), CGPoint(x: 3 + bw + d, y: h - 1), CGPoint(x: 3 + bw, y: h + 3)])
                ctx.fill(shadow, with: .color(.black.opacity(0.35)))
                var top = Path()
                top.addLines([CGPoint(x: 0, y: 0), CGPoint(x: d, y: -dy), CGPoint(x: bw + d, y: -dy), CGPoint(x: bw, y: 0)])
                ctx.fill(top, with: .color(tone.top))
                var seam = Path()
                seam.move(to: CGPoint(x: bw / 2, y: 0))
                seam.addLine(to: CGPoint(x: bw / 2 + d, y: -dy))
                ctx.stroke(seam, with: .color(hex(0xB5823F)), lineWidth: 1.2)
            }
            .frame(width: bw + d + 3, height: h + dy + 4)
            if look.ajar {
                Flap(bw: bw, d: d, dy: dy, tone: tone, angle: open ? atan(2 * geom.flapLift / bw) : 0)
                    .animation(curve, value: open)
            }
            Canvas { ctx, _ in
                var side = Path()
                side.addLines([CGPoint(x: bw, y: dy), CGPoint(x: bw + d, y: 0), CGPoint(x: bw + d, y: h), CGPoint(x: bw, y: h + dy)])
                ctx.fill(side, with: .color(tone.side))
                ctx.fill(Path(roundedRect: CGRect(x: 0, y: dy, width: bw, height: h), cornerRadius: 1), with: .color(tone.front))
                ctx.fill(Path(CGRect(x: 0, y: dy, width: 1, height: h)), with: .color(.black.opacity(0.18)))
            }
            .frame(width: bw + d, height: h + dy)
            label
                .frame(width: bw - 14, alignment: .leading)
                .offset(x: 7, y: dy + th + 6)
            Lid(fraction: item.progress, bw: bw, off: d * 0.55)
                .fill(colour)
                .frame(width: bw + d, height: dy * 0.55 + 1)
                .offset(y: dy - dy * 0.55)
                .animation(curve, value: item.progress)
            Tape(visible: max(0.04, item.progress), end: look.end)
                .fill(colour)
                .overlay { if look.end == "tab" { TapeTab(visible: max(0.04, item.progress)).fill(.black.opacity(0.3)) } }
                .frame(width: bw, height: th)
                .clipped()
                .offset(y: dy)
                .animation(curve, value: item.progress)
        }
        .frame(width: bw + d + 3, height: h + dy + 4, alignment: .topLeading)
        .offset(y: geom.belt - 3 - h - dy)
    }

    private var label: some View {
        let dt = item.detail
        return VStack(alignment: .leading, spacing: 2) {
            Text(breakable)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(hex(0x1C1C1E))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, Fmt.rtlText(item.name) ? .rightToLeft : .leftToRight)
            Group {
                if let problem = dt.problem {
                    let (before, after) = Fmt.joinParts(dt.text)
                    Text("\(before)\(Text(problem).foregroundStyle(problemColour))\(after)")
                } else {
                    Text(dt.text)
                }
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(hex(0x6C6C70))
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 6)
        .frame(width: geom.box - 14, height: labelHeight, alignment: .topLeading)
        .background(.white, in: .rect(cornerRadius: 3))
        .environment(\.layoutDirection, textDirection)
    }

    private var problemColour: Color {
        switch item.state {
        case "stall": hex(0xB25000)
        case "error": hex(0xD70015)
        default: hex(0x6C6C70)
        }
    }
}

/// The right flap and the dark inside under it. The flap leans on its outer hinge.
private struct Flap: View, Animatable {
    let bw: CGFloat, d: CGFloat, dy: CGFloat
    let tone: (top: Color, front: Color, side: Color)
    var angle: CGFloat
    var animatableData: CGFloat {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        Canvas { ctx, _ in
            let pts = [CGPoint(x: bw / 2, y: dy), CGPoint(x: bw, y: dy), CGPoint(x: bw + d, y: 0), CGPoint(x: bw / 2 + d, y: 0)]
            var inside = Path()
            inside.addLines(pts)
            ctx.fill(inside, with: .color(hex(0x5A3A18)))
            let t = tan(angle)
            let skew = { (p: CGPoint) in CGPoint(x: p.x, y: p.y + (p.x - bw) * t) }
            var flap = Path()
            flap.addLines(pts.map(skew))
            ctx.fill(flap, with: .color(tone.top))
            var hinge = Path()
            hinge.move(to: skew(CGPoint(x: bw / 2, y: dy - 0.4)))
            hinge.addLine(to: skew(CGPoint(x: bw, y: dy - 0.4)))
            ctx.stroke(hinge, with: .color(tone.side), lineWidth: 0.8)
        }
        .frame(width: bw + d, height: dy)
        .allowsHitTesting(false)
    }
}

private struct Lid: Shape {
    var fraction: CGFloat
    let bw: CGFloat
    let off: CGFloat
    var animatableData: CGFloat {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in r: CGRect) -> Path {
        let fw = bw * fraction
        var p = Path()
        p.addLines([CGPoint(x: 0, y: r.height), CGPoint(x: fw, y: r.height), CGPoint(x: fw + off, y: 0), CGPoint(x: off, y: 0)])
        p.closeSubpath()
        return p
    }
}

private struct Tape: Shape {
    var visible: CGFloat
    let end: String
    var animatableData: CGFloat {
        get { visible }
        set { visible = newValue }
    }

    func path(in r: CGRect) -> Path {
        let w = r.width * visible, h = r.height
        var p = Path()
        switch end {
        case "torn":
            p.addLines([CGPoint(x: 0, y: 0), CGPoint(x: w - 3, y: 0), CGPoint(x: w, y: h * 0.16), CGPoint(x: w - 3, y: h * 0.33),
                        CGPoint(x: w, y: h * 0.5), CGPoint(x: w - 3, y: h * 0.67), CGPoint(x: w, y: h * 0.84), CGPoint(x: w - 3, y: h), CGPoint(x: 0, y: h)])
        case "angled":
            p.addLines([CGPoint(x: 0, y: 0), CGPoint(x: w, y: 0), CGPoint(x: w - 5, y: h), CGPoint(x: 0, y: h)])
        default:
            p.addRect(CGRect(x: 0, y: 0, width: w, height: h))
        }
        p.closeSubpath()
        return p
    }
}

private struct TapeTab: Shape {
    var visible: CGFloat
    var animatableData: CGFloat {
        get { visible }
        set { visible = newValue }
    }

    func path(in r: CGRect) -> Path {
        Path(CGRect(x: r.width * visible - 5, y: 0, width: 5, height: r.height))
    }
}

// MARK: Leftover

/// Something left on an empty belt about one load in ten: a tape roll or a box cutter.
private struct Leftover: Sendable {
    enum Kind: Sendable {
        case roll(tape: String, fill: Double, tail: Double, at: Double)
        case cutter(colour: String, open: Bool, angle: Double)
    }

    let kind: Kind
    let x: Double

    /// The web's mulberry32 from the same seed.
    static func roll(seed: Int) -> Leftover? {
        var s = Int32(truncatingIfNeeded: seed)
        func r() -> Double {
            s = s &+ 0x6d2b79f5
            let su = UInt32(bitPattern: s)
            var t = Int32(bitPattern: (su ^ (su >> 15)) &* (UInt32(bitPattern: s) | 1))
            let tu = UInt32(bitPattern: t)
            t = Int32(bitPattern: (tu &+ ((tu ^ (tu >> 7)) &* (tu | 61))) ^ tu)
            let f = UInt32(bitPattern: t)
            return Double(f ^ (f >> 14)) / 4294967296
        }
        if r() >= 0.1 { return nil }
        let x = r()
        if r() < 0.65 {
            let kinds = ["packing", "clear", "blue", "masking", "yellow"]
            let tape = kinds[Int(r() * 5)]
            return Leftover(kind: .roll(tape: tape, fill: r(), tail: r(), at: r()), x: x)
        }
        let colours = ["yellow", "orange", "blue", "grey"]
        let colour = colours[Int(r() * 4)]
        let open = r() < 0.6
        return Leftover(kind: .cutter(colour: colour, open: open, angle: -22 + r() * 30), x: x)
    }

    func draw(_ ctx: GraphicsContext, beltY y: CGFloat, width: CGFloat) {
        let x = 40 + x * (width - 90)
        var ctx = ctx
        switch kind {
        case let .roll(tape, fill, tail, at):
            let colours: [String: (Color, Color, Color)] = [
                "packing": (hex(0xB5823F), hex(0xE9BE85), .black.opacity(0.12)),
                "clear": (.white.opacity(0.45), .white.opacity(0.6), .white.opacity(0.5)),
                "blue": (hex(0x0091FF), hex(0x0091FF), .black.opacity(0.18)),
                "masking": (hex(0xE3BB88), hex(0xF3D3A6), .black.opacity(0.1)),
                "yellow": (hex(0xFFD600), hex(0xFFD600), .black.opacity(0.14)),
            ]
            let (side, top, ring) = colours[tape]!
            let core = 5.0, R = core + 2 + fill * 8.5, h = 6.5, k = 0.42, y0 = Double(y) - 3
            let ang = 0.35 + at * 0.5, sx = x + R * cos(ang), sy = y0 + R * k * sin(ang)
            let len = 9 + tail * 10, tw = h * 0.5
            ctx.translateBy(x: x, y: y - 3)
            ctx.scaleBy(x: 1.5, y: 1.5)
            ctx.translateBy(x: -x, y: -(y - 3))
            func ellipse(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double) -> Path {
                Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2))
            }
            ctx.fill(ellipse(x + 2, y0 + 1, R + 2, R * k + 1.5), with: .color(.black.opacity(0.22)))
            var body = Path()
            body.move(to: CGPoint(x: x - R, y: y0 - h))
            body.addLine(to: CGPoint(x: x - R, y: y0))
            for i in 0...24 {
                let a = Double.pi - Double.pi * Double(i) / 24
                body.addLine(to: CGPoint(x: x + R * cos(a), y: y0 + R * k * sin(a)))
            }
            body.addLine(to: CGPoint(x: x + R, y: y0 - h))
            body.closeSubpath()
            ctx.fill(body, with: .color(side))
            ctx.fill(ellipse(x, y0 - h, R, R * k), with: .color(top))
            for f in [0.35, 0.65] {
                let rr = core + 1.6 + (R - core - 1.6) * f
                ctx.stroke(ellipse(x, y0 - h, rr, rr * k), with: .color(ring), lineWidth: 0.8)
            }
            ctx.fill(ellipse(x, y0 - h, core + 1.4, (core + 1.4) * k), with: .color(hex(0xD4A062)))
            ctx.fill(ellipse(x, y0 - h, core, core * k), with: .color(hex(0x5A3A18)))
            var t = Path()
            t.move(to: CGPoint(x: sx, y: sy - h))
            t.addCurve(to: CGPoint(x: sx + 6, y: sy), control1: CGPoint(x: sx + 3, y: sy - h + 1), control2: CGPoint(x: sx + 5, y: sy - 1))
            t.addLine(to: CGPoint(x: sx + 6 + len, y: sy + 0.6))
            t.addLine(to: CGPoint(x: sx + 6 + len + tw * 1.2, y: sy + 0.6 - tw))
            t.addLine(to: CGPoint(x: sx + 6 + tw * 1.2, y: sy - tw))
            t.addCurve(to: CGPoint(x: sx, y: sy - h - 0.8), control1: CGPoint(x: sx + 4, y: sy - h * 0.6), control2: CGPoint(x: sx + 3, y: sy - h + 0.4))
            t.closeSubpath()
            ctx.fill(t, with: .color(top))
        case let .cutter(colour, open, angle):
            let body = ["yellow": hex(0xFFD600), "orange": hex(0xFF9230), "blue": hex(0x0091FF), "grey": hex(0x8E8E93)][colour]!
            let L = 19.0
            ctx.translateBy(x: x - L / 2, y: y - 4)
            ctx.rotate(by: .degrees((angle * 10).rounded() / 10))
            ctx.scaleBy(x: 1.4, y: 1.4)
            ctx.fill(Path(roundedRect: CGRect(x: 1, y: 1.2, width: L, height: 3.2), cornerRadius: 1.6), with: .color(.black.opacity(0.25)))
            ctx.fill(Path(roundedRect: CGRect(x: 0, y: -2.3, width: L, height: 4.6), cornerRadius: 2.2), with: .color(body))
            for i in [3.0, 5, 7] {
                var p = Path()
                p.move(to: CGPoint(x: i, y: -1.4))
                p.addLine(to: CGPoint(x: i, y: 1.4))
                ctx.stroke(p, with: .color(.black.opacity(0.3)), lineWidth: 0.7)
            }
            var blade = Path()
            if open {
                blade.addLines([CGPoint(x: L, y: -1.5), CGPoint(x: L + 6, y: -0.2), CGPoint(x: L + 6.4, y: 0.6), CGPoint(x: L, y: 1.4)])
                blade.closeSubpath()
                ctx.fill(blade, with: .color(.white.opacity(0.85)))
            } else {
                blade.addLines([CGPoint(x: L, y: -1), CGPoint(x: L + 1.4, y: 0), CGPoint(x: L, y: 1)])
                blade.closeSubpath()
                ctx.fill(blade, with: .color(hex(0x8E8E93)))
            }
        }
    }
}

// MARK: Data and formats

nonisolated private enum Fmt {
    static func t(_ key: String, _ vars: [String: Any] = [:]) -> String { WidgetText.t("downloads", key, vars) }

    /// First-strong isolate, so a time or a size keeps its own order inside right-to-left text.
    static func iso(_ text: String) -> String { "\u{2068}\(text)\u{2069}" }

    /// Spoken text carries no isolates.
    static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{2068}", with: "").replacingOccurrences(of: "\u{2069}", with: "")
    }

    static func join(_ text: String, _ part: String) -> String { t("ui.joined", ["text": text, "part": part]) }

    /// The joined template around its part, for a part drawn in its own colour.
    static func joinParts(_ text: String) -> (String, String) {
        let template = t("ui.joined", ["text": text])
        guard let r = template.range(of: "{part}") else { return (template, "") }
        return (String(template[..<r.lowerBound]), String(template[r.upperBound...]))
    }

    static func list(_ items: [String]) -> String {
        items.formatted(.list(type: .and).locale(Locale(identifier: AppLanguage.code)))
    }

    /// The web's dir="auto": the first strong letter decides.
    static func rtlText(_ text: String) -> Bool {
        for u in text.unicodeScalars where u.properties.isAlphabetic {
            return (0x0590...0x08FF).contains(u.value) || (0xFB1D...0xFDFF).contains(u.value) || (0xFE70...0xFEFF).contains(u.value)
        }
        return false
    }

    static func hoursMinutes(_ seconds: Double) -> (h: Int, m: Int) {
        let total = max(1, Int((seconds / 60).rounded(.up)))
        return (total / 60, total % 60)
    }

    /// The web's formatDuration: the two largest units in the interface language.
    static func duration(_ seconds: Double, narrow: Bool) -> String {
        let (h, m) = hoursMinutes(seconds)
        func say(_ v: Int, _ unit: Calendar.Component) -> String {
            let text = unitText(v, unit, narrow ? .abbreviated : .short)
            if !narrow || !latin(text) { return iso(text) }
            let short = unitText(v, unit, .short)
            return iso(latin(short) ? text : short)
        }
        if h >= 24 { return h % 24 > 0 ? "\(say(h / 24, .day)) \(say(h % 24, .hour))" : say(h / 24, .day) }
        if h == 0 { return say(m, .minute) }
        return m > 0 ? "\(say(h, .hour)) \(say(m, .minute))" : say(h, .hour)
    }

    private static func unitText(_ v: Int, _ unit: Calendar.Component, _ style: DateComponentsFormatter.UnitsStyle) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: AppLanguage.code)
        let f = DateComponentsFormatter()
        f.calendar = calendar
        f.unitsStyle = style
        var parts = DateComponents()
        switch unit {
        case .day:
            parts.day = v
            f.allowedUnits = [.day]
        case .hour:
            parts.hour = v
            f.allowedUnits = [.hour]
        default:
            parts.minute = v
            f.allowedUnits = [.minute]
        }
        return f.string(from: parts) ?? WidgetText.number(v)
    }

    private static func latin(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x41...0x5A).contains($0.value) || (0x61...0x7A).contains($0.value) }
    }

    static func percent(_ p: Double) -> String {
        iso(p.formatted(.percent.precision(.fractionLength(0)).rounded(rule: .towardZero).locale(AppLanguage.numberLocale)))
    }

    /// The web's formatByteRate from kilobytes: kB/s whole, larger units to one decimal.
    static func speed(_ bps: Double) -> String {
        let units: [UnitInformationStorage] = [.kilobytes, .megabytes, .gigabytes, .terabytes]
        var k = 0
        while k < units.count - 1 && bps >= pow(1000, Double(k + 2)) { k += 1 }
        var value = bps / pow(1000, Double(k + 1))
        var digits = k == 0 ? 0 : 1
        if k < units.count - 1, (value * pow(10, Double(digits))).rounded() / pow(10, Double(digits)) >= 1000 {
            k += 1
            value = bps / pow(1000, Double(k + 1))
            digits = 1
        }
        let size = Measurement(value: value, unit: units[k]).formatted(
            .measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...digits)))
                .locale(AppLanguage.numberLocale))
        return iso(size + "/s")
    }

    static func reason(_ r: String?) -> String {
        switch r {
        case "noPeers", "missingFiles", "paused": t("ui.reason.\(r ?? "")")
        default: t("ui.reason.error")
        }
    }

    /// The web's finishParts: a finish time in the interface language without its day
    /// period, and the period from the catalogue when the reader's clock has one.
    static func clockParts(_ date: Date, now: Date) -> (String, String) {
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: date)).day ?? 0
        var parts = Locale.Components(identifier: AppLanguage.code)
        parts.hourCycle = Locale.current.hourCycle
        let locale = Locale(components: parts)
        var calendar = Calendar(identifier: AppLanguage.code == "fa" ? .persian : .gregorian)
        calendar.locale = locale
        var style = Date.FormatStyle(locale: locale, calendar: calendar)
        if days >= 7 {
            style = style.month(.abbreviated).day()
        } else if days >= 1 {
            style = style.weekday(.abbreviated).hour(.defaultDigits(amPM: .abbreviated)).minute(.twoDigits)
        } else {
            style = style.hour(.defaultDigits(amPM: .abbreviated)).minute(.twoDigits)
        }
        let shown = date.formatted(style.attributedStyle)
        var time = ""
        var half = false
        for run in shown.runs {
            if run[AttributeScopes.FoundationAttributes.DateFieldAttribute.self] == .amPM {
                half = true
            } else {
                time += String(shown[run.range].characters)
            }
        }
        time = time.trimmingCharacters(in: .whitespaces)
        guard half else { return (time, "") }
        return (time, t(cal.component(.hour, from: date) < 12 ? "ui.am" : "ui.pm"))
    }

    static func clock(_ date: Date, now: Date) -> String {
        let (time, period) = clockParts(date, now: now)
        return iso(period.isEmpty ? time : "\(time) \(period)")
    }

    static func finishedToday(_ finished: [Date], now: Date) -> (count: Int, last: Date?) {
        let from = Calendar.current.startOfDay(for: now)
        let today = finished.filter { $0 >= from && $0 <= now.addingTimeInterval(60) }
        return (today.count, today.max())
    }
}

nonisolated private struct DownloadData: Sendable {
    struct Download: Sendable {
        let name: String
        let progress: Double
        let speed: Double
        let eta: Double?
        let state: String
        let reason: String?

        var detail: (text: String, problem: String?) {
            let p = Fmt.percent(progress)
            if state != "run" { return (p, Fmt.reason(reason)) }
            guard let eta else { return (p, nil) }
            return (Fmt.t("ui.progressLeft", ["percent": p, "left": Fmt.duration(eta, narrow: true)]), nil)
        }

        var spoken: String {
            let p = Fmt.percent(progress)
            if state != "run" { return Fmt.t("ui.sayProblem", ["name": name, "percent": p, "reason": Fmt.reason(reason)]) }
            guard let eta else { return Fmt.t("ui.sayNoEta", ["name": name, "percent": p]) }
            return Fmt.t("ui.sayItem", ["name": name, "percent": p, "left": Fmt.duration(eta, narrow: false)])
        }
    }

    struct Summary: Sendable {
        var kind = "done"
        var seconds: Double?
        var moving = 0
        var speed = 0.0
        var stalled = 0
        var failed = 0
        var reason: String?
    }

    var items: [Download]
    var summary: Summary
    var finished: [Date]
    var link: String

    init(_ o: [String: JSONValue]) {
        items = (o["items"]?.arrayValue ?? []).compactMap(\.objectValue).compactMap { i in
            guard let name = i["name"]?.stringValue, !name.isEmpty, let progress = i["progress"]?.doubleValue, progress.isFinite else { return nil }
            return Download(name: name, progress: progress, speed: i["speed"]?.doubleValue ?? 0, eta: i["eta"]?.doubleValue,
                            state: i["state"]?.stringValue ?? "run", reason: i["reason"]?.stringValue)
        }
        let s = o["summary"]?.objectValue ?? [:]
        let kinds = ["time", "stall", "error", "paused"]
        if let kind = s["kind"]?.stringValue, kinds.contains(kind) {
            summary = Summary(kind: kind, seconds: s["seconds"]?.doubleValue, moving: Int(s["moving"]?.doubleValue ?? 0),
                              speed: s["speed"]?.doubleValue ?? 0, stalled: Int(s["stalled"]?.doubleValue ?? 0),
                              failed: Int(s["failed"]?.doubleValue ?? 0), reason: s["reason"]?.stringValue)
        } else {
            summary = Summary()
        }
        finished = (o["finished"]?.arrayValue ?? []).compactMap { $0.doubleValue }.filter(\.isFinite).map { Date(timeIntervalSince1970: $0 / 1000) }
        link = o["link"]?.stringValue ?? ""
    }

    /// The web's demo: three moving downloads and one with no peers.
    static func demo(now: Date) -> DownloadData {
        let gb = 1e9
        func job(_ name: String, _ size: Double, _ base: Double, _ speed: Double) -> JSONValue {
            let progress = min(0.99, base + 0.06)
            return .object(["name": .string(name), "progress": .number(progress), "speed": .number(speed),
                            "eta": .number(((1 - progress) * size / speed).rounded()), "state": .string("run")])
        }
        let jobs: [JSONValue] = [
            job("Fedora-Workstation-Live-43.iso", 2.4 * gb, 0.8, 9.8e6),
            job("Sintel.2010.mkv", 1.1 * gb, 0.5, 6.2e6),
            job("ubuntu-26.04-desktop-amd64.iso", 6.1 * gb, 0.3, 11.2e6),
        ]
        let etas = jobs.compactMap { $0.objectValue?["eta"]?.doubleValue }
        let order = jobs.sorted { ($0.objectValue?["eta"]?.doubleValue ?? 0) < ($1.objectValue?["eta"]?.doubleValue ?? 0) }
        let stall: JSONValue = .object(["name": .string("big-buck-bunny-4k-60fps.mkv"), "progress": .number(0.23), "speed": .number(0),
                                        "state": .string("stall"), "reason": .string("noPeers")])
        let ms = now.timeIntervalSince1970 * 1000
        return DownloadData([
            "items": .array(order + [stall]),
            "summary": .object(["kind": .string("time"), "seconds": .number(etas.max() ?? 0), "moving": .number(3),
                                "speed": .number(9.8e6 + 6.2e6 + 11.2e6), "stalled": .number(1), "failed": .number(0)]),
            "finished": .array([.number(ms - 27 * 60000), .number(ms - 2.5 * 3600000), .number(ms - 5 * 3600000)]),
        ])
    }
}
