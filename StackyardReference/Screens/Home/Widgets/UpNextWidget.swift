import SwiftUI
import UIKit

/// The web's upnext widget: coming episodes, films and albums from Sonarr,
/// Radarr and Lidarr, soonest first.
struct UpNextWidget: View {
    let item: Item

    @Environment(\.serverClient) private var client
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.openURL) private var openURL
    @AppStorage(PrefKey.demoWidgetData) private var demoWidgetData = false
    @State private var data: UpNextData?
    @State private var failure: WidgetFailure?

    private var count: Int { item.widgetSize == .large ? 7 : 3 }
    private var small: Bool { item.widgetSize == .small }

    var body: some View {
        let design = HomeLayout.design(of: item.widgetSize)
        TimelineView(.everyMinute) { timeline in
            content(now: timeline.date, design: design)
        }
        .frame(width: design.width, height: design.height)
        .onAppear { seed() }
        .task(id: client?.baseURL) { await poll() }
        .announcesFailure(failure, loaded: data != nil, name: item.label.isEmpty ? WidgetText.t("upnext", "widget.label") : item.label)
    }

    private var dark: Bool { colorScheme == .dark }
    private var secondary: Color {
        if contrast == .increased { return dark ? hex(0xEBEBF5) : hex(0x3C3C43) }
        return .accessibleSecondary
    }

    @ViewBuilder private func content(now: Date, design: (width: Double, height: Double)) -> some View {
        let demo = self.data == nil && (client == nil || demoWidgetData)
        let data: UpNextData? = demo ? UpNextData.demo() : self.data
        let failure: WidgetFailure? = demo ? nil : self.failure
        let pending = data == nil
        let list = Array((data ?? UpNextData.demo()).visible(now).prefix(count))
        let missing = data?.missing ?? []
        let capped = (!missing.isEmpty && !list.isEmpty) || failure != nil
        let rowH = (design.height - 32) / Double(count)
        let rows = list.map { UpNextRow($0, now: now, small: small) }
        let gutter = min(max(44, rows.map(\.gutterWidth).max() ?? 44), small ? 56 : 76)
        ZStack(alignment: .topLeading) {
            if data != nil && list.isEmpty && failure == nil {
                nothing(data)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                        rowView(row, gutter: gutter, placeholder: pending)
                            .frame(height: rowH)
                            .opacity(capped && i == rows.count - 1 && rows.count == count ? 0 : 1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(16)
                .redacted(reason: pending ? .placeholder : [])
                .disabled(pending)
                .accessibilityHidden(pending)
                .staleData(failure != nil && !pending)
            }
            if let failure {
                WidgetFailureCaption(failure: failure)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(.bottom, 12)
            } else if !missing.isEmpty {
                let note = UpNextData.note(missing)
                WidgetFailureCaption(glyph: note.glyph, line: note.line)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(note.spoken)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(.bottom, 12)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(WidgetText.t("upnext", "widget.label"))
    }

    @ViewBuilder private func nothing(_ data: UpNextData?) -> some View {
        let caption = WidgetFailureCaption(glyph: nil, line: WidgetText.t("upnext", "ui.nothing", ["days": localiseDigits(String(data?.days ?? 90))]), center: true)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        if let s = data?.calendar, let url = URL(string: s) {
            Button { openURL(url) } label: { caption.contentShape(.rect) }
                .buttonStyle(.plain)
        } else {
            caption
        }
    }

    @ViewBuilder private func rowView(_ row: UpNextRow, gutter: CGFloat, placeholder: Bool) -> some View {
        let label = HStack(spacing: 9) {
            VStack(alignment: .trailing, spacing: 0) {
                Text(row.top)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(row.today ? (dark ? hex(0xFF4245) : hex(0xD70015)) : Color(.label))
                    .frame(height: 13 * 1.2)
                Text(row.bottom)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(secondary)
                    .frame(height: 11 * 1.2)
            }
            .monospacedDigit()
            .lineLimit(1)
            .frame(width: gutter, alignment: .trailing)
            RoundedRectangle(cornerRadius: 2)
                .fill(placeholder ? Color(.quaternaryLabel) : barColour(row.kind))
                .frame(width: 3)
                .padding(.vertical, 7)
            VStack(alignment: .leading, spacing: 0) {
                Text(row.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(.label))
                    .autoDirection(row.title)
                    .frame(height: 18)
                detailLine(row)
                    .font(.system(size: 12))
                    .foregroundStyle(secondary)
                    .frame(height: 16)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 8)
        .frame(maxHeight: .infinity)
        let spoken = WidgetText.t("upnext", "ui.sayItem", ["title": row.title, "detail": row.detail, "when": "\(row.top) \(row.bottom)"])
        if let s = row.link, let url = URL(string: s) {
            Button { openURL(url) } label: { label }
                .buttonStyle(RowPress())
                .padding(.horizontal, -8)
                .accessibilityLabel(spoken)
                .accessibilityAddTraits(.isLink)
        } else {
            label
                .padding(.horizontal, -8)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken)
        }
    }

    /// The name keeps the lead text whole and is cut first, as the web's split line.
    @ViewBuilder private func detailLine(_ row: UpNextRow) -> some View {
        if !row.name.isEmpty, row.detail.hasSuffix(row.name) {
            HStack(spacing: 0) {
                Text(String(row.detail.dropLast(row.name.count))).fixedSize()
                Text(row.name).truncationMode(.tail).autoDirection(row.name)
            }
            .autoDirection(row.detail)
        } else {
            Text(row.detail).autoDirection(row.detail)
        }
    }

    private func barColour(_ kind: String) -> Color {
        switch kind {
        case "film": dark ? hex(0xFFD600) : hex(0xB25000)
        case "album": dark ? hex(0x30D158) : hex(0x248A3D)
        default: Color(.systemBlue)
        }
    }

    private func seed() {
        guard data == nil, let raw = client?.cache.widget(LaunchCache.key(item.id, nil)), let value = try? JSONDecoder().decode(JSONValue.self, from: raw) else { return }
        data = UpNextData(value)
    }

    private func poll() async {
        guard let client else {
            data = nil
            failure = nil
            return
        }
        while !Task.isCancelled {
            do throws(ServerError) {
                let raw = try await client.widgetData(id: item.id, endpoint: nil)
                if let value = try? JSONDecoder().decode(JSONValue.self, from: raw) {
                    data = UpNextData(value)
                    failure = nil
                }
            } catch {
                failure = WidgetFailure(error)
            }
            try? await Task.sleep(for: .seconds(900))
        }
    }
}

private struct RowPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect)
            .background(
                ContainerRelativeShape()
                    .fill(Color(.label).opacity(0.08))
                    .opacity(configuration.isPressed ? 1 : 0)
                    .animation(.linear(duration: 0.12), value: configuration.isPressed)
            )
    }
}

nonisolated struct UpNextData: Sendable {
    struct Entry: Sendable {
        let o: [String: JSONValue]
        var kind: String { o["kind"]?.stringValue ?? "episode" }
        var title: String { o["title"]?.stringValue ?? "" }
        var at: Date? { o["at"]?.stringValue.flatMap(UpNextData.instant) }
        var day: String { o["day"]?.stringValue ?? "" }
        var ends: Date? { o["ends"]?.stringValue.flatMap(UpNextData.instant) }
        var dayDate: Date? { UpNextData.localDay(day) }
        var when: Date { at ?? dayDate ?? .distantFuture }
        func string(_ k: String) -> String { o[k]?.stringValue ?? "" }
        func int(_ k: String) -> Int? { o[k]?.doubleValue.map(Int.init) }
        func bool(_ k: String) -> Bool { o[k]?.boolValue ?? false }
    }

    struct Missing: Sendable {
        let app: String
        let kind: String?
        let code: String?
    }

    var items: [Entry] = []
    var missing: [Missing] = []
    var days = 90
    var calendar: String?

    init(_ v: JSONValue) {
        let o = v.objectValue ?? [:]
        items = (o["items"]?.arrayValue ?? []).compactMap { $0.objectValue.map(Entry.init) }.filter { $0.o["title"]?.stringValue != nil }
        missing = (o["missing"]?.arrayValue ?? []).compactMap { m in
            m.objectValue.map { Missing(app: $0["app"]?.stringValue ?? "", kind: $0["kind"]?.stringValue, code: $0["code"]?.stringValue) }
        }
        days = Int(o["days"]?.doubleValue ?? 90)
        calendar = o["calendar"]?.stringValue
    }

    private init() {}

    static func instant(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    /// A day item's date is a calendar day: read it as local midnight, never UTC.
    static func localDay(_ s: String) -> Date? {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: s)
    }

    /// The web's visibleItems: a timed item goes once it ends; a day item stays all day.
    func visible(_ now: Date) -> [Entry] {
        let today = Self.dayString(now)
        return items.filter { i in
            if i.at != nil { return (i.ends ?? i.at!) > now }
            return !i.day.isEmpty && i.day >= today
        }
        .sorted { $0.when < $1.when }
    }

    static func dayString(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func note(_ missing: [Missing]) -> (glyph: String, line: String, spoken: String) {
        let names = ["sonarr": "Sonarr", "radarr": "Radarr", "lidarr": "Lidarr"]
        let kinds = Array(Set(missing.map { $0.kind ?? "" }))
        let codes = Array(Set(missing.map { $0.code ?? "" }))
        let failure = kinds.count == 1
            ? WidgetFailure(kind: kinds[0], code: codes.count == 1 ? codes[0] : nil)
            : WidgetFailure(kind: "network")
        var apps: [String] = []
        for m in missing where !apps.contains(names[m.app] ?? m.app) { apps.append(names[m.app] ?? m.app) }
        let line = WidgetText.t("upnext", "ui.appProblem", ["app": apps.joined(separator: ", "), "problem": failure.line])
        let spoken = kinds.count > 1
            ? missing.map { m in
                WidgetText.t("upnext", "ui.appProblem", ["app": names[m.app] ?? m.app, "problem": WidgetFailure(kind: m.kind, code: m.code).line])
            }.joined(separator: ", ")
            : line
        return (failure.glyph, line, spoken)
    }

    /// The web's demo list, built around today.
    static func demo() -> UpNextData {
        var d = UpNextData()
        let cal = Calendar.current
        let now = Date.now
        func at(_ days: Int, _ hour: Int) -> Date {
            cal.date(bySettingHour: hour, minute: 0, second: 0, of: cal.date(byAdding: .day, value: days, to: now)!)!
        }
        let iso = ISO8601DateFormatter()
        func episode(_ days: Int, _ hour: Int, _ title: String, _ s: Int, _ e: Int, _ name: String) -> Entry {
            let t = at(days, hour)
            return Entry(o: ["kind": .string("episode"), "title": .string(title), "at": .string(iso.string(from: t)),
                             "season": .number(Double(s)), "episode": .number(Double(e)), "lastEpisode": .number(Double(e)),
                             "name": .string(name), "premiere": .bool(e == 1),
                             "ends": .string(iso.string(from: t.addingTimeInterval(50 * 60)))])
        }
        func dayItem(_ days: Int, _ fields: [String: JSONValue]) -> Entry {
            let day = dayString(cal.date(byAdding: .day, value: days, to: now)!)
            return Entry(o: fields.merging(["day": .string(day)]) { a, _ in a })
        }
        d.items = [
            episode(0, 21, "Northbound", 2, 4, "The Long Pass"),
            episode(1, 20, "Fieldwork", 1, 8, "Hollow Ground"),
            dayItem(3, ["kind": .string("film"), "title": .string("Glass Harbor"), "release": .string("digital")]),
            episode(4, 21, "Low Tide", 3, 1, "Return"),
            dayItem(6, ["kind": .string("album"), "title": .string("Quiet Rooms"), "artist": .string("Ada North"), "albumType": .string("album")]),
            episode(9, 20, "Fieldwork", 1, 9, "Signal"),
            dayItem(12, ["kind": .string("film"), "title": .string("The Ninth Lantern"), "release": .string("cinema")]),
        ]
        return d
    }
}

/// One row's text, as the web builds it.
nonisolated struct UpNextRow: Sendable {
    let kind: String
    let title: String
    let detail: String
    let name: String
    let top: String
    let bottom: String
    let today: Bool
    let link: String?

    init(_ i: UpNextData.Entry, now: Date, small: Bool) {
        kind = i.kind == "film" || i.kind == "album" ? i.kind : "episode"
        title = i.title
        link = i.string("link").isEmpty ? nil : i.string("link")
        func join(_ text: String, _ part: String) -> String {
            text.isEmpty ? part : WidgetText.t("upnext", "ui.detailPart", ["text": text, "part": part])
        }
        func t(_ key: String) -> String { WidgetText.t("upnext", key) }
        switch i.kind {
        case "film":
            let release = ["cinema": "releases.opt.cinema", "digital": "releases.opt.digital", "physical": "releases.opt.physical"]
            detail = t(release[i.string("release")] ?? "releases.opt.digital")
            name = ""
        case "album":
            let type = ["album": "ui.album", "ep": "ui.ep", "single": "ui.single"][i.string("albumType")].map(t) ?? ""
            detail = [i.string("artist"), type].filter { !$0.isEmpty }.reduce("", join)
            name = ""
        default:
            let mark = i.bool("premiere") ? t("ui.premiere")
                : i.string("finale") == "series" ? t("ui.seriesFinale")
                : i.string("finale") == "season" ? t("ui.seasonFinale") : ""
            let shown = !small && mark.isEmpty ? i.string("name") : ""
            var code = ""
            if i.int("season") == 0 { code = t("ui.special") }
            else if let s = i.int("season"), let e = i.int("episode") {
                code = episodeCode(s, e, i.int("lastEpisode") ?? e)
            }
            let parts = [code, mark, shown].filter { !$0.isEmpty }
            detail = parts.isEmpty ? t("ui.newEpisode") : parts.reduce("", join)
            name = parts.isEmpty ? "" : shown
        }
        let date = i.at ?? i.dayDate ?? now
        let cal = Calendar.current
        let off = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: date)).day ?? 0
        today = off == 0
        let lang = Locale(identifier: AppLanguage.code)
        func fmt(_ template: String) -> String {
            let f = DateFormatter()
            f.locale = lang
            f.setLocalizedDateFormatFromTemplate(template)
            return f.string(from: date)
        }
        top = off == 0 ? t(small ? "ui.todayShort" : "ui.today") : fmt("EEE")
        if i.at != nil && off < 7 {
            let h24 = [.zeroToTwentyThree, .oneToTwentyFour].contains(Locale.current.hourCycle)
            let minutes = cal.component(.minute, from: date) != 0
            bottom = fmt(h24 ? (minutes ? "Hmm" : "H") : (minutes ? "hmma" : "ha"))
        } else {
            bottom = off < 7 ? fmt("d") : fmt("MMMd")
        }
    }

    var gutterWidth: CGFloat {
        let a = (top as NSString).size(withAttributes: [.font: UIFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)]).width
        let b = (bottom as NSString).size(withAttributes: [.font: UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)]).width
        return ceil(max(a, b))
    }
}

/// The web's shared episode code, from the dashboard's widget strings.
nonisolated private func episodeCode(_ season: Int, _ episode: Int, _ last: Int) -> String {
    let forms: [String: (String, String)] = [
        "en": ("S{season}, E{episode}", "S{season}, E{first}\u{2013}{last}"),
        "de": ("S{season}, F{episode}", "S{season}, F{first}\u{2013}{last}"),
        "es": ("T{season}, E{episode}", "T{season}, E{first}\u{2013}{last}"),
        "fr": ("S{season}, \u{00C9}{episode}", "S{season}, \u{00C9}{first}\u{2013}{last}"),
        "fa": ("\u{0641}\u{0635}\u{0644} {season}\u{060C} \u{0642}\u{0633}\u{0645}\u{062A} {episode}", "\u{0641}\u{0635}\u{0644} {season}\u{060C} \u{0642}\u{0633}\u{0645}\u{062A} {first}\u{2013}{last}"),
        "zh-Hans": ("\u{7B2C}{season}\u{5B63}\u{7B2C}{episode}\u{96C6}", "\u{7B2C}{season}\u{5B63}\u{7B2C}{first}\u{2013}{last}\u{96C6}"),
    ]
    let form = forms[AppLanguage.code] ?? forms["en"]!
    let n = { (v: Int) in localiseDigits(String(v)) }
    if last > episode {
        return form.1.replacingOccurrences(of: "{season}", with: n(season))
            .replacingOccurrences(of: "{first}", with: n(episode)).replacingOccurrences(of: "{last}", with: n(last))
    }
    return form.0.replacingOccurrences(of: "{season}", with: n(season)).replacingOccurrences(of: "{episode}", with: n(episode))
}

/// The web's localiseDigits: each ASCII digit in the chosen language's digits, no separators.
nonisolated private func localiseDigits(_ text: String) -> String {
    text.map { c in c.isASCII && c.isNumber ? WidgetText.number(Int(String(c)) ?? 0) : String(c) }.joined()
}

private extension View {
    /// The web's dir="auto": the first strong letter sets the text's direction.
    func autoDirection(_ text: String) -> some View {
        modifier(AutoDirection(text: text))
    }
}

private struct AutoDirection: ViewModifier {
    let text: String

    func body(content: Content) -> some View {
        if let rtl = firstStrongIsRightToLeft(text) {
            content.environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
        } else {
            content
        }
    }
}

nonisolated private func firstStrongIsRightToLeft(_ text: String) -> Bool? {
    for u in text.unicodeScalars {
        switch u.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter:
            switch u.value {
            case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF, 0x10800...0x10FFF, 0x1E800...0x1EFFF: return true
            default: return false
            }
        default: continue
        }
    }
    return nil
}

private func hex(_ v: UInt32) -> Color {
    Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
}
