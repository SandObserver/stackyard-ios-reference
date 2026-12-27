import SwiftUI
import UIKit

/// The web's github widget: open pull requests, or a contribution calendar.
/// Gitea, Forgejo and GitLab send the same shapes.
struct GitHubWidget: View {
    let item: Item

    @Environment(\.serverClient) private var client
    @AppStorage(PrefKey.demoWidgetData) private var demoWidgetData = false
    @State private var data: GitData?
    @State private var failure: WidgetFailure?

    private var config: [String: JSONValue] { item.raw["widgetConfig"]?.objectValue ?? [:] }
    private var contributions: Bool { config["githubView"]?.stringValue == "contributions" }

    var body: some View {
        let size = item.widgetSize
        let design = HomeLayout.design(of: size)
        Group {
            if contributions {
                ContributionsView(size: size, data: data, failure: failure, loading: loading)
            } else {
                PullRequestsView(
                    size: size,
                    data: data ?? (loading ? GitData.placeholder : nil),
                    failure: failure,
                    loading: loading,
                    user: config["githubUser"]?.stringValue ?? "",
                    gitlab: config["githubService"]?.stringValue == "gitlab"
                )
            }
        }
        .frame(width: design.width, height: design.height)
        .onAppear { seed() }
        .task(id: "\(client?.baseURL.absoluteString ?? "")|\(demoWidgetData)") { await poll() }
        .announcesFailure(failure, loaded: data != nil, name: item.label.isEmpty ? WidgetText.t("github", "widget.label") : item.label)
    }

    private var loading: Bool { data == nil && failure == nil }

    private func seed() {
        guard data == nil, let raw = client?.cache.widget(LaunchCache.key(item.id, "data")), let value = try? JSONDecoder().decode(JSONValue.self, from: raw) else { return }
        data = GitData(value)
    }

    private func poll() async {
        guard let client else {
            data = GitData.demo()
            return
        }
        var everOk = false
        var fails = 0
        while !Task.isCancelled {
            do throws(ServerError) {
                let raw = try await client.widgetData(id: item.id, endpoint: "data")
                if let value = try? JSONDecoder().decode(JSONValue.self, from: raw) {
                    data = GitData(value)
                    failure = nil
                    everOk = true
                    fails = 0
                }
            } catch {
                fails += 1
                if demoWidgetData {
                    data = GitData.demo()
                    failure = nil
                } else if !everOk || fails >= (contributions ? 1 : 2) {
                    failure = WidgetFailure(error)
                }
            }
            try? await Task.sleep(for: .seconds(contributions ? 300 : 60))
        }
    }
}

nonisolated struct GitData: Sendable {
    struct PullRequest: Sendable {
        let number: Int?
        let title: String
        let repo: String
        let url: String?
    }

    struct Day: Sendable {
        let date: String
        let count: Int
    }

    var total = 0
    var filters: [String] = []
    var allURL: String?
    var items: [PullRequest] = []
    var weeks: [[Day]] = []
    var profileURL: String?

    init(_ v: JSONValue) {
        let o = v.objectValue ?? [:]
        total = max(0, Int(o["totalCount"]?.doubleValue ?? o["totalContributions"]?.doubleValue ?? 0))
        filters = (o["filters"]?.arrayValue ?? []).compactMap(\.stringValue)
        allURL = o["allUrl"]?.stringValue
        profileURL = o["profileUrl"]?.stringValue
        items = (o["items"]?.arrayValue ?? []).compactMap { raw in
            guard let pr = raw.objectValue else { return nil }
            let number = pr["number"]?.doubleValue.map(Int.init)
            let title = pr["title"]?.stringValue ?? ""
            guard !title.isEmpty || number != nil else { return nil }
            return PullRequest(number: number, title: title.isEmpty ? "#\(number ?? 0)" : title,
                               repo: pr["repo"]?.stringValue ?? "", url: pr["url"]?.stringValue)
        }
        if let slots = o["slots"]?.arrayValue {
            (weeks, total) = Self.slotWeeks(slots)
        } else {
            weeks = (o["weeks"]?.arrayValue ?? []).map { week in
                (week.objectValue?["contributionDays"]?.arrayValue ?? []).compactMap { d in
                    guard let day = d.objectValue, let date = day["date"]?.stringValue else { return nil }
                    return Day(date: date, count: max(0, Int(day["contributionCount"]?.doubleValue ?? 0)))
                }
            }
        }
    }

    private init() {}

    /// Stands in for the list while the first reply loads. Shown only redacted.
    static let placeholder: GitData = {
        var g = GitData()
        g.total = 12
        g.items = (1...4).map { PullRequest(number: $0, title: String(repeating: "x", count: 22 + $0 * 3), repo: "xxxxxxxx/xxxxxxxx", url: nil) }
        return g
    }()

    /// The web's demo: a seeded calendar that ends today.
    static func demo() -> GitData {
        var g = GitData()
        var seed: Int64 = 1337
        func rnd() -> Double {
            seed = (seed &* 1103515245 &+ 12345) & 0x7fffffff
            return Double(seed) / Double(0x7fffffff)
        }
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        var day = cal.date(byAdding: .day, value: -52 * 7 - (cal.component(.weekday, from: today) - 1), to: today)!
        while day <= today {
            if cal.component(.weekday, from: day) == 1 { g.weeks.append([]) }
            let count = rnd() < 0.45 ? 0 : Int(rnd() * 14) + 1
            g.total += count
            g.weeks[g.weeks.count - 1].append(Day(date: isoDay(day), count: count))
            day = cal.date(byAdding: .day, value: 1, to: day)!
        }
        return g
    }

    static func isoDay(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// The web's slotWeeks: [unix seconds, count] pairs into Sunday-first weeks.
    static func slotWeeks(_ slots: [JSONValue]) -> ([[Day]], Int) {
        var perDay: [String: Int] = [:]
        for s in slots {
            guard let pair = s.arrayValue, pair.count >= 2, let t = pair[0].doubleValue, let c = pair[1].doubleValue, c > 0 else { continue }
            perDay[isoDay(Date(timeIntervalSince1970: t)), default: 0] += Int(c)
        }
        let cal = Calendar.current
        let now = Date.now
        let offset = -52 * 7 - (cal.component(.weekday, from: now) - 1)
        var weeks: [[Day]] = []
        var total = 0
        for d in offset...0 {
            let day = cal.date(byAdding: .day, value: d, to: cal.date(bySettingHour: 12, minute: 0, second: 0, of: now)!)!
            if cal.component(.weekday, from: day) == 1 || weeks.isEmpty { weeks.append([]) }
            let date = isoDay(day)
            let count = perDay[date] ?? 0
            total += count
            weeks[weeks.count - 1].append(Day(date: date, count: count))
        }
        return (weeks, total)
    }
}

/// Shared colours and type for both views.
private struct GitInk {
    let dark: Bool

    var background: Color { Color(.secondarySystemGroupedBackground) }
    var primary: Color { .primary }
    var secondary: Color { .accessibleSecondary }
}

/// The head: a 14 pt label, then the figure and its 14 pt line.
private struct GitHead: View {
    let label: String
    let figure: String
    let sub: String
    let numberSize: CGFloat
    let spread: Bool
    let subLines: Int
    let width: CGFloat
    let ink: GitInk

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ink.secondary)
                .lineLimit(1)
            if spread { Spacer(minLength: 0) }
            VStack(alignment: .leading, spacing: 2) {
                let px = Self.fit(figure, numberSize, width)
                Text(figure)
                    .font(.system(size: px, weight: .bold))
                    .monospacedDigit()
                    .kerning(-0.03 * px)
                    .foregroundStyle(ink.primary)
                    .lineLimit(1)
                    .frame(height: px * 1.05)
                Text(sub)
                    .font(.system(size: 14))
                    .foregroundStyle(ink.secondary)
                    .lineLimit(subLines)
                    .lineSpacing(18 - 16.7)
                    .frame(minHeight: 18, alignment: .top)
            }
        }
        .frame(width: width, alignment: .leading)
    }

    /// The web's fitText: one point smaller at a time, down to 20, until it fits.
    static func fit(_ text: String, _ size: CGFloat, _ width: CGFloat) -> CGFloat {
        var px = size
        while px > 20 {
            let font = UIFont.monospacedDigitSystemFont(ofSize: px, weight: .bold)
            let w = (text as NSString).size(withAttributes: [.font: font, .kern: -0.03 * px]).width
            if w <= width { break }
            px -= 1
        }
        return px
    }
}

/// Opens a link with the web's pressed state: a soft fill reaching 4 pt past the row.
private struct GitLink<Label: View>: View {
    let url: String?
    let spoken: String
    let dark: Bool
    @ViewBuilder let label: Label
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let url, let target = URL(string: url) {
            Button { openURL(target) } label: { label }
                .buttonStyle(GitPress(dark: dark))
                .accessibilityLabel(spoken)
                .accessibilityAddTraits(.isLink)
        } else {
            label
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken)
        }
    }
}

private struct GitPress: ButtonStyle {
    let dark: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect)
            .background {
                RoundedRectangle(cornerRadius: 10)
                    .fill(dark ? Color.white.opacity(0.08) : hex(0x3C3C43).opacity(0.08))
                    .padding(-4)
                    .opacity(configuration.isPressed ? 1 : 0)
            }
    }
}

private struct PullRequestsView: View {
    let size: WidgetSize
    let data: GitData?
    let failure: WidgetFailure?
    let loading: Bool
    let user: String
    let gitlab: Bool

    @Environment(\.layoutDirection) private var direction
    @Environment(\.colorScheme) private var colorScheme

    private var rows: Int { size == .small ? 0 : size == .medium ? 3 : 4 }
    private var noun: String { gitlab ? WidgetText.t("github", "ui.mergeRequests") : WidgetText.t("github", "ui.pullRequests") }
    private var numberSize: CGFloat { size == .small ? 44 : size == .medium ? 40 : 50 }

    var body: some View {
        let ink = GitInk(dark: colorScheme == .dark)
        let design = HomeLayout.design(of: size)
        let inner = design.width - 32
        VStack(spacing: 4) {
            Group {
                if size == .medium {
                    HStack(alignment: .top, spacing: 20) {
                        head(ink, width: 124, spread: true)
                        list(ink, width: inner - 144)
                    }
                } else if size == .small {
                    head(ink, width: inner, spread: true)
                } else {
                    VStack(alignment: .leading, spacing: 13) {
                        head(ink, width: inner, spread: false)
                        list(ink, width: inner)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .redacted(reason: loading ? .placeholder : [])
            .allowsHitTesting(!loading)
            .opacity(failure != nil && data == nil ? 0 : 1)
            .staleData(failure != nil)
            if let failure { WidgetFailureCaption(failure: failure) }
        }
        .padding(16)
        .background(ink.background)
    }

    private var filterLine: String {
        let list = (data?.filters.isEmpty ?? true) ? ["created"] : data!.filters
        return list.map { WidgetText.t("github", "githubPrFilters.opt." + $0) }
            .formatted(.list(type: .and, width: .narrow).locale(Locale(identifier: AppLanguage.code)))
    }

    private func head(_ ink: GitInk, width: CGFloat, spread: Bool) -> some View {
        let total = data.map { WidgetText.number($0.total) } ?? "\u{2014}"
        let spoken = loading ? String(localized: "Loading") : "\(noun), \(total) \(filterLine), \(WidgetText.t("github", "ui.viewAll"))"
        return GitLink(url: data?.allURL, spoken: spoken, dark: ink.dark) {
            GitHead(label: noun, figure: total, sub: data == nil ? "" : filterLine, numberSize: numberSize,
                    spread: spread, subLines: 2, width: width, ink: ink)
                .frame(maxHeight: spread ? .infinity : nil, alignment: .topLeading)
        }
    }

    private func repoName(_ repo: String) -> String {
        let own = user.lowercased() + "/"
        return !user.isEmpty && repo.lowercased().hasPrefix(own) ? String(repo.dropFirst(own.count)) : repo
    }

    @ViewBuilder private func list(_ ink: GitInk, width: CGFloat) -> some View {
        let items = Array((data?.items ?? []).prefix(rows))
        if data != nil && items.isEmpty {
            Text(gitlab ? WidgetText.t("github", "ui.noMrs") : WidgetText.t("github", "ui.noPrs"))
                .font(.system(size: 14))
                .foregroundStyle(ink.secondary)
                .multilineTextAlignment(.center)
                .frame(width: width)
                .frame(maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: size == .medium ? 7 : 13) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, pr in
                    let repo = repoName(pr.repo)
                    let ref = pr.number.map { "\(repo) #\($0)" } ?? repo
                    GitLink(url: pr.url, spoken: "\(ref): \(pr.title)", dark: ink.dark) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(pr.title)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(ink.primary)
                                .frame(width: width, height: 14 * 1.3, alignment: .leading)
                                .environment(\.layoutDirection, autoDirection(pr.title, direction))
                            Text(repo)
                                .font(.system(size: 12))
                                .foregroundStyle(ink.secondary)
                                .frame(width: width, height: 12 * 1.3, alignment: .leading)
                                .environment(\.layoutDirection, autoDirection(repo, direction))
                        }
                        .lineLimit(1)
                        .frame(width: width, alignment: .leading)
                    }
                }
            }
            .frame(width: width, alignment: .leading)
            .frame(maxHeight: size == .medium ? .infinity : nil, alignment: size == .medium ? .center : .top)
            .accessibilityHidden(loading)
        }
    }
}

private struct ContributionsView: View {
    let size: WidgetSize
    let data: GitData?
    let failure: WidgetFailure?
    let loading: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.layoutDirection) private var direction
    @State private var marked: GitData.Day?
    @State private var markedAt: CGRect = .zero
    @State private var settle: Task<Void, Never>?
    @Environment(\.openURL) private var openURL

    private var grid: (cols: Int, bands: Int) { size == .small ? (0, 0) : size == .medium ? (10, 1) : (26, 2) }
    private var numberSize: CGFloat { size == .small ? 44 : size == .medium ? 40 : 50 }
    private var gap: CGFloat { size == .medium ? 3 : 2 }

    var body: some View {
        let ink = GitInk(dark: colorScheme == .dark)
        let design = HomeLayout.design(of: size)
        let inner = design.width - 32
        let total = data.map { WidgetText.number($0.total) } ?? (loading ? WidgetText.number(1234) : "\u{2014}")
        let spoken = loading ? String(localized: "Loading")
            : data == nil ? failure?.line ?? WidgetText.t("github", "view.contributions.label")
            : failure?.line ?? WidgetText.t("github", "ui.contributionsAria", ["total": total])
        VStack(spacing: 4) {
            GitLink(url: data?.profileURL, spoken: spoken, dark: ink.dark) {
                Group {
                    if size == .medium {
                        HStack(alignment: .top, spacing: 20) {
                            head(ink, total, width: 124, spread: true)
                            plot(ink, width: inner - 144).frame(maxHeight: .infinity)
                        }
                    } else if size == .small {
                        head(ink, total, width: inner, spread: true)
                    } else {
                        VStack(alignment: .leading, spacing: 13) {
                            head(ink, total, width: inner, spread: false)
                            plot(ink, width: inner).frame(maxHeight: .infinity, alignment: .bottom)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .redacted(reason: loading ? .placeholder : [])
            .allowsHitTesting(!loading)
            .opacity(failure != nil && data == nil ? 0 : 1)
            .staleData(failure != nil)
            if let failure { WidgetFailureCaption(failure: failure) }
        }
        .padding(16)
        .background(ink.background)
        .coordinateSpace(.named("widget"))
        .overlay(alignment: .topLeading) {
            tip(ink, in: design)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .environment(\.layoutDirection, .leftToRight)
        }
    }

    private func head(_ ink: GitInk, _ total: String, width: CGFloat, spread: Bool) -> some View {
        GitHead(label: WidgetText.t("github", "view.contributions.label"), figure: total, sub: WidgetText.t("github", "ui.lastYear"), numberSize: numberSize,
                spread: spread, subLines: 1, width: width, ink: ink)
            .frame(maxHeight: spread ? .infinity : nil, alignment: .topLeading)
    }

    private func colour(_ level: Int, _ dark: Bool) -> Color {
        switch level {
        case 1: dark ? hex(0x0E4429) : hex(0x9BE9A8)
        case 2: dark ? hex(0x006D32) : hex(0x40C463)
        case 3: dark ? hex(0x26A641) : hex(0x30A14E)
        case 4: dark ? hex(0x39D353) : hex(0x216E39)
        default: dark ? Color.white.opacity(0.07) : Color.black.opacity(0.06)
        }
    }

    /// The web's levelsOf: quartiles of the non-zero days.
    private static func levels(_ weeks: [[GitData.Day]]) -> (Int) -> Int {
        let nz = weeks.flatMap { $0 }.map(\.count).filter { $0 > 0 }.sorted()
        func q(_ p: Double) -> Int { nz.isEmpty ? 1 : nz[Int(floor(p * Double(nz.count - 1)))] }
        let cut = [q(0.25), q(0.5), q(0.75)]
        return { c in c <= 0 ? 0 : c <= cut[0] ? 1 : c <= cut[1] ? 2 : c <= cut[2] ? 3 : 4 }
    }

    private enum Cell { case empty, future, day(GitData.Day, Int) }

    private func columns() -> [[Cell]] {
        let weeks = data?.weeks ?? []
        let level = Self.levels(weeks)
        let today = GitData.isoDay(.now)
        let count = grid.cols * grid.bands
        var shown: [[GitData.Day]?] = Array(weeks.suffix(count)).map { $0 }
        while shown.count < count { shown.insert(nil, at: 0) }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let parse = DateFormatter()
        parse.calendar = utc
        parse.timeZone = utc.timeZone
        parse.dateFormat = "yyyy-MM-dd"
        return shown.map { week in
            var slots: [GitData.Day?] = Array(repeating: nil, count: 7)
            for d in week ?? [] where d.date <= today {
                if let date = parse.date(from: d.date) { slots[utc.component(.weekday, from: date) - 1] = d }
            }
            let known = slots.contains { $0 != nil }
            return slots.map { d in d.map { .day($0, level($0.count)) } ?? (known ? .future : .empty) }
        }
    }

    @ViewBuilder private func plot(_ ink: GitInk, width: CGFloat) -> some View {
        if grid.cols > 0 {
            let cols = columns()
            let cell = (width - gap * CGFloat(grid.cols - 1)) / CGFloat(grid.cols)
            let radius: CGFloat = size == .medium ? 3 : 2
            VStack(spacing: 14) {
                ForEach(0..<grid.bands, id: \.self) { b in
                    HStack(spacing: gap) {
                        ForEach(0..<grid.cols, id: \.self) { c in
                            VStack(spacing: gap) {
                                ForEach(0..<7, id: \.self) { r in
                                    switch cols[b * grid.cols + c][r] {
                                    case .future: Color.clear.frame(width: cell, height: cell)
                                    case .empty: RoundedRectangle(cornerRadius: radius).fill(colour(0, ink.dark)).frame(width: cell, height: cell)
                                    case .day(let d, let l):
                                        RoundedRectangle(cornerRadius: radius)
                                            .fill(colour(l, ink.dark))
                                            .frame(width: cell, height: cell)
                                            .overlay {
                                                if marked?.date == d.date {
                                                    RoundedRectangle(cornerRadius: radius + 1.5)
                                                        .stroke(ink.dark ? Color.white : .black, lineWidth: 1.5)
                                                        .padding(-0.75)
                                                }
                                            }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .frame(width: width)
            .coordinateSpace(.named("plot"))
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(key: PlotFrame.self, value: proxy.frame(in: .named("widget")))
                }
            }
            .onPreferenceChange(PlotFrame.self) { plotFrame = $0 }
            .highPriorityGesture(
                SpatialTapGesture(coordinateSpace: .named("plot"))
                    .onEnded { value in pick(value.location, cols: cols, cell: cell) }
            )
            .accessibilityHidden(true)
        }
    }

    @State private var plotFrame: CGRect = .zero

    private struct Spot {
        let day: GitData.Day
        let band: Int
        let shownCol: Int
        let row: Int
    }

    private func pick(_ p: CGPoint, cols: [[Cell]], cell: CGFloat) {
        settle?.cancel()
        guard let found = hit(p, cols: cols, cell: cell), !found.block.isEmpty else {
            marked = nil
            if let s = data?.profileURL, let url = URL(string: s) { openURL(url) }
            return
        }
        let block = found.block
        let fresh = found.exact.flatMap { $0.day.date == marked?.date ? nil : $0 }
        let current = block.firstIndex { $0.day.date == marked?.date }
        let spot = fresh ?? current.map { block[($0 + 1) % block.count] } ?? block[block.count - 1]
        let step = cell + gap
        let bandH = 7 * cell + 6 * gap + 14
        marked = spot.day
        markedAt = CGRect(x: plotFrame.minX + CGFloat(spot.shownCol) * step,
                          y: plotFrame.minY + CGFloat(spot.band) * bandH + CGFloat(spot.row) * step,
                          width: cell, height: cell)
        settle = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { marked = nil }
        }
    }

    private func hit(_ p: CGPoint, cols: [[Cell]], cell: CGFloat) -> (exact: Spot?, block: [Spot])? {
        let step = cell + gap
        let bandH = 7 * cell + 6 * gap + 14
        let b = Int(p.y / bandH)
        let shownCol = Int(p.x / step)
        let r = min(6, Int((p.y - CGFloat(b) * bandH) / step))
        guard p.x >= 0, p.y >= 0, b < grid.bands, shownCol < grid.cols else { return nil }
        let span = max(1, Int(ceil((24 + gap) / step)))
        let colBlock = min(shownCol / span, max(0, grid.cols / span - 1))
        let rowBlock = min(r / span, max(0, 7 / span - 1))
        let colEnd = colBlock == grid.cols / span - 1 ? grid.cols : (colBlock + 1) * span
        let rowEnd = rowBlock == 7 / span - 1 ? 7 : (rowBlock + 1) * span
        var block: [Spot] = []
        for sc in colBlock * span..<colEnd {
            let c = direction == .rightToLeft ? grid.cols - 1 - sc : sc
            for row in rowBlock * span..<rowEnd {
                if case .day(let d, _) = cols[b * grid.cols + c][row] {
                    block.append(Spot(day: d, band: b, shownCol: sc, row: row))
                }
            }
        }
        block.sort { $0.day.date < $1.day.date }
        let exact = block.first { $0.shownCol == shownCol && $0.row == r }
        return (exact, block)
    }

    @ViewBuilder private func tip(_ ink: GitInk, in design: (width: Double, height: Double)) -> some View {
        if let d = marked {
            let text = WidgetText.t("github", "ui.dayContributions", ["count": d.count, "day": Self.dayName(d.date)])
            let font = UIFont.systemFont(ofSize: 12, weight: .semibold)
            let w = (text as NSString).size(withAttributes: [.font: font]).width + 16
            let h: CGFloat = 23
            let x = min(max(8, markedAt.midX - w / 2), design.width - w - 8)
            let above = markedAt.minY - h - 6
            Text(text)
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .environment(\.layoutDirection, direction)
                .padding(.horizontal, 8)
                .frame(height: h)
                .background(ink.dark ? hex(0x3A3A3C) : .white, in: .rect(cornerRadius: 8))
                .shadow(color: ink.dark ? .clear : .black.opacity(0.18), radius: 3, y: 1)
                .fixedSize()
                .offset(x: x, y: above >= 4 ? above : markedAt.maxY + 6)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    static func dayName(_ iso: String) -> String {
        let p = DateFormatter()
        p.timeZone = TimeZone(identifier: "UTC")
        p.dateFormat = "yyyy-MM-dd"
        guard let d = p.date(from: iso) else { return iso }
        let locale = Locale(identifier: AppLanguage.code)
        return d.formatted(Date.FormatStyle(locale: locale, calendar: locale.calendar, timeZone: TimeZone(identifier: "UTC")!).month(.abbreviated).day())
    }
}

private struct PlotFrame: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}

private func autoDirection(_ text: String, _ inherited: LayoutDirection) -> LayoutDirection {
    for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {
        switch scalar.value {
        case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF: return .rightToLeft
        default: return .leftToRight
        }
    }
    return inherited
}

private func hex(_ v: UInt32) -> Color {
    Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
}
