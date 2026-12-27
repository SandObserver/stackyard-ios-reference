import SwiftUI
import UIKit

/// The web's backup widget: one card per slot, a white front with a folded
/// corner and a back in the status colour. A tap shows the back; a second tap
/// within 3 seconds opens the backup app.
struct BackupWidget: View {
    let item: Item

    @Environment(\.serverClient) private var client
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL
    @AppStorage(PrefKey.demoWidgetData) private var demoWidgetData = false
    @State private var jobs: [BackupJob?]?
    @State private var failure: WidgetFailure?
    @State private var revealed: Int?
    @State private var haikus: [[[String]]?] = []

    private var config: [String: JSONValue] { item.raw["widgetConfig"]?.objectValue ?? [:] }
    private var medium: Bool { item.widgetSize != .small }
    private var count: Int { medium ? 3 : 1 }

    private var slots: [BackupSlot?] {
        let raw = config["slots"]?.arrayValue ?? []
        return (0..<count).map { i in
            guard i < raw.count, let slot = raw[i].objectValue, let job = slot["jobId"]?.stringValue, !job.isEmpty else { return nil }
            return BackupSlot(slot)
        }
    }

    private var pollSeconds: Int {
        let raw = config["slots"]?.arrayValue ?? []
        let first = raw.compactMap(\.objectValue).first { !($0["provider"]?.stringValue ?? "").isEmpty }
        let value = first?["dupPollSec"]?.doubleValue.map(Int.init) ?? Int(first?["dupPollSec"]?.stringValue ?? "") ?? 60
        return max(10, value)
    }

    private var loading: Bool { jobs == nil && failure == nil }
    private var stale: Bool { jobs != nil && failure != nil }

    var body: some View {
        let layout = HomeLayout.design(of: item.widgetSize)
        let design = CGSize(width: layout.width, height: layout.height)
        let card = Self.cardSize(design, medium: medium)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ForEach(0..<count, id: \.self) { i in
                    cardView(i, size: card)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .redacted(reason: loading ? .placeholder : [])
            .staleData(stale)
            if let failure {
                WidgetFailureCaption(failure: failure)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)
            }
        }
        .padding(10)
        .frame(width: design.width, height: design.height)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(WidgetText.t("backup", "ui.backupStatus"))
        .onAppear { seed() }
        .task(id: "\(client?.baseURL.absoluteString ?? "")|\(demoWidgetData)") { await poll() }
        .announcesFailure(failure, loaded: jobs != nil, name: item.label.isEmpty ? WidgetText.t("backup", "widget.label") : item.label)
        .onAppear { if haikus.count != count { haikus = assignHaikus() } }
        .task(id: revealed) {
            guard revealed != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            revealed = nil
        }
    }

    /// The web's mobile card: 62% of the inner width at a 0.68 aspect on a
    /// square tile, 90% of the inner height on a wide one.
    private static func cardSize(_ design: CGSize, medium: Bool) -> CGSize {
        let inner = design.width - 20
        if medium {
            let h = ((design.height - 20) * 0.9).rounded()
            return CGSize(width: (h * 0.68).rounded(), height: h)
        }
        let w = (inner * 0.62).rounded()
        return CGSize(width: w, height: min((w / 0.68).rounded(), design.height - 20))
    }

    private func cardView(_ i: Int, size: CGSize) -> some View {
        let slot = slots[i]
        let job = slot == nil ? nil : jobs?[safe: i] ?? nil
        let state = BackupCardState(slot: slot, job: job, failure: slot == nil || jobs != nil ? nil : failure)
        let link = job?.link ?? slot?.href ?? ""
        return BackupCard(state: state, haiku: haikus[safe: i] ?? nil, seed: UInt32(i * 9371 + 3), revealed: revealed == i)
            .frame(width: size.width, height: size.height)
            .contentShape(.rect(cornerRadius: 10))
            .onTapGesture {
                guard slot != nil else { return }
                if revealed == i {
                    revealed = nil
                    if let url = URL(string: link), !link.isEmpty { openURL(url) }
                } else {
                    revealed = i
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(loading ? String(localized: "Loading") : state.spoken)
            .accessibilityAddTraits(link.isEmpty ? [] : .isLink)
            .accessibilityAction {
                if let url = URL(string: link), !link.isEmpty { openURL(url) }
            }
            .accessibilityHidden(slot == nil)
    }

    private func assignHaikus() -> [[[String]]?] {
        let pool = BackupCard.haikus.shuffled()
        if !medium { return slots.map { $0 == nil ? nil : pool } }
        let active = slots.indices.filter { slots[$0] != nil }
        guard let chosen = active.randomElement() else { return slots.map { _ in nil } }
        return slots.indices.map { $0 == chosen ? pool : nil }
    }

    private func seed() {
        guard jobs == nil, let raw = client?.cache.widget(LaunchCache.key(item.id, "slots")),
              let list = try? JSONDecoder().decode([JSONValue].self, from: raw) else { return }
        jobs = list.map { BackupJob($0) }
    }

    private func poll() async {
        guard let client else {
            jobs = slots.map { $0.map(BackupJob.demo) }
            return
        }
        var everOk = false
        var fails = 0
        while !Task.isCancelled {
            var running = false
            do throws(ServerError) {
                let data = try await client.widgetData(id: item.id, endpoint: "slots")
                let list = (try? JSONDecoder().decode([JSONValue].self, from: data)) ?? []
                let decoded = list.map { BackupJob($0) }
                jobs = decoded
                failure = nil
                everOk = true
                fails = 0
                running = decoded.contains { $0?.status == "running" }
            } catch {
                fails += 1
                if demoWidgetData {
                    jobs = slots.map { $0.map(BackupJob.demo) }
                    failure = nil
                } else if !everOk || fails >= (pollSeconds >= 300 ? 1 : 2) {
                    failure = WidgetFailure(error)
                }
            }
            try? await Task.sleep(for: .seconds(running ? 5 : pollSeconds))
        }
    }
}

nonisolated struct BackupSlot: Sendable {
    let name: String
    let href: String

    init(_ raw: [String: JSONValue]) {
        let provider = raw["provider"]?.stringValue ?? ""
        let names = ["duplicati": "Duplicati", "kopia": "Kopia", "pbs": "Proxmox Backup Server", "backrest": "Backrest"]
        let custom = raw["customName"]?.stringValue ?? ""
        name = custom.isEmpty ? names[provider] ?? "" : custom
        let hrefKey = ["duplicati": "dupHref", "kopia": "kopiaHref", "pbs": "pbsHref", "backrest": "backrestHref"][provider]
        href = hrefKey.flatMap { raw[$0]?.stringValue } ?? ""
    }
}

nonisolated struct BackupJob: Sendable {
    var name: String?
    var status: String?
    var lastFinished: Date?
    var nextRun: Date?
    var pausedUntil: Date?
    var link: String?
    var error: WidgetFailure?

    init?(_ value: JSONValue) {
        guard let o = value.objectValue else { return nil }
        name = o["name"]?.stringValue
        status = o["status"]?.stringValue
        lastFinished = Self.date(o["lastFinished"])
        nextRun = Self.date(o["nextRun"])
        pausedUntil = Self.date(o["pausedUntil"])
        link = o["link"]?.stringValue
        if let kind = o["error"]?.stringValue {
            error = WidgetFailure(kind: kind, code: o["errorCode"]?.stringValue)
        }
    }

    private init(demo slot: BackupSlot) {
        name = slot.name.isEmpty ? "Backup" : slot.name
        status = "healthy"
        lastFinished = .now.addingTimeInterval(-3 * 3600)
        nextRun = .now.addingTimeInterval(21 * 3600)
    }

    static func demo(_ slot: BackupSlot) -> BackupJob { BackupJob(demo: slot) }

    /// The web's parseDate: epoch milliseconds, /Date(ms)/, compact or ISO 8601.
    static func date(_ value: JSONValue?) -> Date? {
        if let ms = value?.doubleValue { return Date(timeIntervalSince1970: ms / 1000) }
        guard let s = value?.stringValue?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        if let m = s.firstMatch(of: /\/Date\((-?\d+)([+-]\d{4})?\)\//), let ms = Double(m.1) {
            return Date(timeIntervalSince1970: ms / 1000)
        }
        if let m = s.wholeMatch(of: /(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})Z?/) {
            return ISO8601DateFormatter().date(from: "\(m.1)-\(m.2)-\(m.3)T\(m.4):\(m.5):\(m.6)Z")
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: s) { return d }
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: s) { return d }
        // Keep. Kopia sends nanoseconds, and ISO8601DateFormatter reads at most milliseconds.
        if let m = s.wholeMatch(of: /(.+T\d{2}:\d{2}:\d{2})\.(\d{3})\d*(Z|[+-]\d{2}:\d{2})/) {
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return iso.date(from: "\(m.1).\(m.2)\(m.3)")
        }
        return nil
    }
}

/// What one card shows.
nonisolated struct BackupCardState: Sendable {
    enum Kind: Sendable { case inactive, idle, job, failed }

    let kind: Kind
    let name: String
    let status: String
    let color: UInt32?
    let mark: String?
    let meta: [String]
    let spoken: String
    let running: Bool

    init(slot: BackupSlot?, job: BackupJob?, failure: WidgetFailure?) {
        running = job?.status == "running"
        guard let slot else {
            (kind, name, status, color, mark, meta, spoken) = (.inactive, "", "", nil, nil, [], "")
            return
        }
        if let line = job?.error ?? failure {
            let shown = job?.name ?? slot.name
            kind = .failed
            name = shown.isEmpty ? "\u{2014}" : shown
            status = line.line
            color = nil
            mark = "failed"
            meta = []
            spoken = shown.isEmpty ? line.line : Self.t("ui.summary", ["name": shown, "status": line.line])
            return
        }
        guard let job else {
            (kind, name, status, color, mark, meta, spoken) = (.idle, "\u{2014}", "", nil, nil, [], "")
            return
        }
        kind = .job
        let s = job.status ?? ""
        name = job.name ?? "\u{2014}"
        color = switch s {
        case "healthy": 0x30D158
        case "warning": 0xFFD600
        case "running": 0x0091FF
        case "paused": 0x8E8E93
        case "error", "missed": 0xFF4245
        default: nil
        }
        mark = switch s {
        case "error", "missed": "failed"
        case "healthy", "warning", "paused", "running": s
        default: nil
        }
        let word: String? = ["healthy", "warning", "error", "missed", "paused"].contains(s) ? Self.t("ui.status.\(s)") : nil
        let last = s == "running" ? "" : Self.relative(job.lastFinished)
        let next = (s != "running" && s != "paused" && job.nextRun != nil) ? Self.relative(job.nextRun) : ""
        let until = s == "paused" ? Self.clock(job.pausedUntil) : ""
        if s == "running" {
            meta = [Self.t("ui.runningNow")]
        } else {
            let failed = s == "error" || s == "missed"
            let first = failed || s == "paused" ? word ?? s : Self.t("ui.lastAt", ["when": last])
            let second: String? = s == "paused" ? Self.t("ui.untilAt", ["when": until])
                : next.isEmpty ? nil : Self.t("ui.nextAt", ["when": next])
            meta = [first] + (second.map { [$0] } ?? [])
        }
        status = s == "running" ? Self.t("ui.running") : word ?? Self.t("ui.unknown")
        let shownName = job.name.flatMap { $0.isEmpty ? nil : $0 } ?? Self.t("widget.label")
        var parts = [Self.t("ui.summary", ["name": shownName, "status": status])]
        if !until.isEmpty { parts.append(Self.t("ui.pausedAria", ["when": until])) }
        if !last.isEmpty { parts.append(Self.t("ui.lastAria", ["when": last])) }
        if !next.isEmpty { parts.append(Self.t("ui.nextAria", ["when": next])) }
        let list = parts.formatted(.list(type: .and, width: .narrow).locale(Locale(identifier: AppLanguage.code)))
        spoken = AppLanguage.code == "en" ? list.replacingOccurrences(of: " and ", with: ", ") : list
    }

    static func t(_ key: String, _ vars: [String: Any] = [:]) -> String { WidgetText.t("backup", key, vars) }

    /// The web's relativeTime: minutes below an hour, hours below a day, then days.
    static func relative(_ date: Date?) -> String {
        guard let date else { return "\u{2014}" }
        let s = date.timeIntervalSinceNow
        let abs = Swift.abs(s)
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        f.dateTimeStyle = .numeric
        f.locale = Locale(identifier: AppLanguage.code)
        var parts = DateComponents()
        let sign = s < 0 ? -1 : 1
        if abs < 3600 { parts.minute = sign * max(1, Int((abs / 60).rounded())) }
        else if abs < 86400 { parts.hour = sign * Int((abs / 3600).rounded()) }
        else { parts.day = sign * Int((abs / 86400).rounded()) }
        return f.localizedString(from: parts)
    }

    /// A time today, a weekday within the week, else a month and day, in the
    /// interface language and its calendar with the reader's clock.
    static func clock(_ date: Date?) -> String {
        guard let date else { return "\u{2014}" }
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: .now), to: cal.startOfDay(for: date)).day ?? 0
        var components = Locale.Components(identifier: AppLanguage.code)
        components.hourCycle = Locale.current.hourCycle
        let locale = Locale(components: components)
        var calendar = Calendar(identifier: AppLanguage.code == "fa" ? .persian : .gregorian)
        calendar.locale = locale
        let style = Date.FormatStyle(locale: locale, calendar: calendar)
        if days < 1 { return date.formatted(style.hour().minute()) }
        if days < 7 { return date.formatted(style.weekday(.abbreviated)) }
        return date.formatted(style.month(.abbreviated).day())
    }
}

/// One card, front and back, at the web's mobile sizes.
struct BackupCard: View {
    let state: BackupCardState
    let haiku: [[String]]?
    let seed: UInt32
    let revealed: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var direction

    private static let fold: CGFloat = 26
    private static let ink = Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255)

    static var haikus: [[String]] {
        WidgetText.t("backup", "ui.haikus")
            .split(separator: "\n").map { $0.split(separator: "|").map(String.init) }
            .filter { $0.count >= 2 }
    }

    private var dark: Bool { colorScheme == .dark }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .topLeading) {
                back(size)
                front(size)
                    .opacity(revealed ? 0 : 1)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: revealed)
                if let mark = state.mark {
                    BackupMark(kind: mark)
                        .foregroundStyle(markInk)
                        .frame(width: 11, height: 11)
                        .offset(x: size.width - 14, y: 3)
                }
            }
            .clipShape(.rect(cornerRadius: 10))
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private var statusColor: Color? {
        switch state.color {
        case 0x30D158?: Color(.systemGreen)
        case 0xFFD600?: Color(.systemYellow)
        case 0x0091FF?: Color(.systemBlue)
        case 0x8E8E93?: Color(.systemGray)
        case 0xFF4245?: Color(.systemRed)
        default: state.color.map { hex($0) }
        }
    }

    private var markInk: Color {
        if state.color != nil { return Self.ink }
        return .primary
    }

    private var backFill: Color {
        switch state.kind {
        case .inactive: Color(.systemGray5)
        case .job where statusColor != nil: statusColor!
        default: dark ? .white.opacity(0.06) : .black.opacity(0.06)
        }
    }

    private var backInk: Color {
        if state.color != nil { return .black }
        return dark ? .white : Self.ink
    }

    private func back(_ size: CGSize) -> some View {
        ZStack(alignment: .bottomLeading) {
            Rectangle().fill(backFill)
            BackupPlaceholder(haiku: haiku, front: false, seed: seed, rtl: direction == .rightToLeft)
                .frame(height: size.height - 48)
                .frame(maxHeight: .infinity, alignment: .top)
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)
                metaLines
                    .padding(.bottom, 2)
                BackupName(text: state.kind == .failed ? state.status : state.name, width: size.width - 14)
            }
            .foregroundStyle(backInk)
            .padding(EdgeInsets(top: 4, leading: 7, bottom: 8, trailing: 7))
            .frame(width: size.width, height: 100, alignment: .bottomLeading)
            .background(backFill)
        }
    }

    /// Two 14.3 pt lines, as the web's 11 px text at line-height 1.3.
    private var metaLines: some View {
        let lines: [String] = switch state.kind {
        case .job where state.running: [state.meta.first ?? "", " "]
        case .job: state.meta
        default: [" ", " "]
        }
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                HStack(spacing: 3) {
                    if i == 0 && state.running { SyncIcon() }
                    Text(line)
                }
                .frame(height: 14.3)
            }
        }
        .font(.system(size: 11, weight: .medium))
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.layoutDirection, direction)
    }

    private var frontFill: Color {
        state.kind == .inactive ? (dark ? hex(0x636366) : hex(0xF2F2F7)) : .white
    }

    private func front(_ size: CGSize) -> some View {
        ZStack(alignment: .bottomLeading) {
            Rectangle().fill(frontFill)
            BackupPlaceholder(haiku: haiku, front: true, seed: seed, rtl: direction == .rightToLeft)
                .frame(height: size.height - 48)
                .frame(maxHeight: .infinity, alignment: .top)
            BackupName(text: state.name, width: size.width - 14)
                .foregroundStyle(state.kind == .inactive ? (dark ? hex(0xF2F2F7) : hex(0x636366)) : Self.ink)
                .padding(EdgeInsets(top: 4, leading: 7, bottom: 8, trailing: 7))
                .frame(width: size.width, alignment: .leading)
                .background(frontFill)
        }
        .clipShape(FoldedCard(fold: Self.fold))
    }
}

/// The card front: a rectangle with its top-right corner cut at 45 degrees.
private struct FoldedCard: Shape {
    let fold: CGFloat
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - fold, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY + fold))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            p.closeSubpath()
        }
    }
}

/// The web's fitName: 15 pt bold, smaller only while a word is wider than the
/// card, then one cut line at 11 pt. Lines are 1.18 times the size apart.
private struct BackupName: View {
    let text: String
    let width: CGFloat

    var body: some View {
        let size = Self.size(text, width)
        let px = size ?? 11
        let rows = size == nil ? [text] : Self.rows(text, width, px)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                Text(row)
                    .font(.system(size: px, weight: .bold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(height: px * 1.18)
            }
        }
        .frame(width: width, alignment: .leading)
        .environment(\.layoutDirection, startsRightToLeft(text) ? .rightToLeft : .leftToRight)
    }

    /// Greedy word wrap into at most two rows; the second keeps the rest and is cut.
    static func rows(_ text: String, _ width: CGFloat, _ px: CGFloat) -> [String] {
        let font = UIFont.systemFont(ofSize: px, weight: .bold)
        func w(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: [.font: font]).width }
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        var first = ""
        var used = 0
        for word in words {
            let next = first.isEmpty ? word : first + " " + word
            if w(next) > width, !first.isEmpty { break }
            first = next
            used += 1
        }
        let rest = words.dropFirst(used).joined(separator: " ")
        return rest.isEmpty ? [first] : [first, rest]
    }

    static func size(_ text: String, _ width: CGFloat) -> CGFloat? {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        for px in stride(from: 15.0, through: 11, by: -1) {
            let font = UIFont.systemFont(ofSize: px, weight: .bold)
            let widest = words.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
            if widest <= width { return px }
        }
        return nil
    }
}

/// The status mark in the folded corner, from the web's 12-unit paths.
private struct BackupMark: View {
    let kind: String
    var body: some View {
        Canvas { context, size in
            let k = size.width / 12
            let path: Path = switch kind {
            case "healthy": Path { p in p.move(to: .init(x: 2.2, y: 6.4)); p.addLine(to: .init(x: 4.8, y: 9)); p.addLine(to: .init(x: 9.8, y: 3.4)) }
            case "warning": Path { p in p.move(to: .init(x: 6, y: 1.8)); p.addLine(to: .init(x: 6, y: 6.8)); p.move(to: .init(x: 6, y: 10.1)); p.addLine(to: .init(x: 6, y: 10.2)) }
            case "failed": Path { p in p.move(to: .init(x: 2.7, y: 2.7)); p.addLine(to: .init(x: 9.3, y: 9.3)); p.move(to: .init(x: 9.3, y: 2.7)); p.addLine(to: .init(x: 2.7, y: 9.3)) }
            case "paused": Path { p in p.move(to: .init(x: 4, y: 2.5)); p.addLine(to: .init(x: 4, y: 9.5)); p.move(to: .init(x: 8, y: 2.5)); p.addLine(to: .init(x: 8, y: 9.5)) }
            case "running": Path { p in
                p.addArc(center: .init(x: 6, y: 6), radius: 4.2, startAngle: .zero, endAngle: .degrees(-62), clockwise: false)
                p.move(to: .init(x: 10.2, y: 1.6)); p.addLine(to: .init(x: 10.2, y: 3.8)); p.addLine(to: .init(x: 8, y: 3.8))
            }
            default: Path()
            }
            context.stroke(path.applying(CGAffineTransform(scaleX: k, y: k)), with: .foreground,
                           style: StrokeStyle(lineWidth: 2 * k, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

/// The spinning sync glyph beside "Running…".
private struct SyncIcon: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let turn = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4 * 360
            Canvas { context, size in
                let k = size.width / 16
                var p = Path()
                p.addArc(center: .init(x: 8, y: 8), radius: 5.5, startAngle: .zero, endAngle: .degrees(-71.7), clockwise: false)
                p.move(to: .init(x: 13.5, y: 2.5)); p.addLine(to: .init(x: 13.5, y: 5)); p.addLine(to: .init(x: 11, y: 5))
                context.stroke(p.applying(CGAffineTransform(scaleX: k, y: k)), with: .foreground,
                               style: StrokeStyle(lineWidth: 1.6 * k, lineCap: .round, lineJoin: .round))
            }
            .rotationEffect(.degrees(turn))
        }
        .environment(\.layoutDirection, .leftToRight)
        .frame(width: 10, height: 10)
        .accessibilityHidden(true)
    }
}

/// The web's drawPh: rows of dashes and dots with an optional haiku, from a
/// fixed seed so both faces and every redraw match.
private struct BackupPlaceholder: View {
    let haiku: [[String]]?
    let front: Bool
    let seed: UInt32
    let rtl: Bool

    var body: some View {
        Canvas { context, size in
            Self.draw(&context, size: size, haikus: haiku, front: front, seed: seed, rtl: rtl)
        }
        .accessibilityHidden(true)
    }

    private struct Rng {
        var s: UInt32
        mutating func next() -> Double {
            s = s &* 1664525 &+ 1013904223
            return Double(s) / 4294967296
        }
    }

    static func draw(_ ctx: inout GraphicsContext, size: CGSize, haikus: [[String]]?, front: Bool, seed: UInt32, rtl: Bool) {
        let W = size.width, H = size.height
        guard W > 0, H > 0 else { return }
        var rng = Rng(s: seed)
        let dotC: Color = front ? .black.opacity(0.08) : .white.opacity(0.35)
        let dashC: Color = front ? .black.opacity(0.06) : .white.opacity(0.28)
        let textC: Color = front ? .black.opacity(0.20) : .white.opacity(0.50)
        let pad = 10.0, usable = W - pad * 2, rowH = 3.0, gap = 5.0, step = rowH + gap
        let textH = 11.0, textStep = textH + gap
        let font = UIFont.systemFont(ofSize: textH, weight: .bold)
        func textW(_ s: String) -> Double { (s as NSString).size(withAttributes: [.font: font]).width }

        let haiku = (haikus ?? []).first { lines in
            2 + step + Double(lines.count - 1) * textStep + textH <= H && lines.allSatisfy { textW($0) + 7 <= usable }
        }

        enum Entry { case plain, text(String) }
        var plan: [Entry] = []
        if let haiku, !haiku.isEmpty {
            let plainN = Int((max(0, H - Double(haiku.count) * textStep) + gap) / step)
            let minTop = min(3, max(1, Int(Double(plainN) * 0.35)))
            let between = max(1, (plainN - minTop) / max(1, haiku.count))
            let after = max(0, plainN - minTop - between * (haiku.count - 1))
            plan += Array(repeating: .plain, count: minTop)
            for (i, line) in haiku.enumerated() {
                plan.append(.text(line))
                if i < haiku.count - 1 { plan += Array(repeating: .plain, count: between) }
            }
            plan += Array(repeating: .plain, count: after)
        } else {
            plan = Array(repeating: .plain, count: Int((H + gap) / step))
        }

        func bar(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double, _ c: Color) {
            guard w > 0, h > 0 else { return }
            ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: min(r, w / 2, h / 2)), with: .color(c))
        }

        var y = 2.0
        for entry in plan {
            if y > H { break }
            switch entry {
            case .text(let line):
                let lineW = textW(line)
                let ldW = min(4 + floor(rng.next() * 10), usable - lineW - 3)
                bar(pad, y + textH / 2 - 1, ldW, 2, 1, dashC)
                let text = ctx.resolve(Text(verbatim: rtl ? "\u{2067}\(line)\u{2069}" : line).font(.system(size: textH, weight: .bold)).foregroundStyle(textC))
                let emTop = font.ascender - textH * font.ascender / (font.ascender - font.descender)
                ctx.draw(text, at: CGPoint(x: pad + ldW + 3, y: y - emTop), anchor: .topLeading)
                let rdX = pad + ldW + 3 + lineW + 3
                let rdW = max(4, usable - (ldW + 3 + lineW + 3))
                if rdX + rdW <= W - pad { bar(rdX, y + textH / 2 - 1, rdW, 2, 1, dashC) }
                y += textStep
            case .plain:
                var x = pad
                let segs = 1 + Int(floor(rng.next() * 3))
                let budget = usable / Double(segs)
                for _ in 0..<segs {
                    let segW = floor((0.3 + rng.next() * 0.6) * budget)
                    if rng.next() < 0.18 {
                        let d = 2 + floor(rng.next() * 2)
                        let n = 2 + Int(floor(rng.next() * 4))
                        for i in 0..<n {
                            let dx = x + Double(i) * (d + 2)
                            if dx + d > W - pad { break }
                            ctx.fill(Path(ellipseIn: CGRect(x: dx, y: y + rowH / 2 - d / 2, width: d, height: d)), with: .color(dotC))
                        }
                    } else {
                        bar(x, y, segW, rowH, 1.5, dashC)
                    }
                    x += budget
                }
                y += step
            }
        }
    }
}

/// The web's dir="auto": the first strong letter decides.
private func startsRightToLeft(_ text: String) -> Bool {
    for u in text.unicodeScalars where u.properties.isAlphabetic {
        return (0x0590...0x08FF).contains(u.value) || (0xFB1D...0xFDFF).contains(u.value) || (0xFE70...0xFEFF).contains(u.value)
    }
    return false
}

private func hex(_ v: UInt32) -> Color {
    Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
