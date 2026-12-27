import SwiftUI

struct SystemSummaryWidget: View {
    let item: Item

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @Environment(\.serverClient) private var client
    @AppStorage(PrefKey.demoWidgetData) private var demoWidgetData = false
    @State private var start = Date.now
    @State private var live: SystemLive?
    @State private var failure: WidgetFailure?
    @State private var link: String?

    private static let columnCount = 24
    private static let tickSeconds = 10.0
    private static let speedSeconds = 60.0
    private static let slotDefaults = ["#FF375F", "#30D158", "#00D2E0"]

    private var light: Bool { colorScheme == .light }
    private var small: Bool { item.widgetSize == .small }
    private var demo: Bool { live == nil && (client == nil || demoWidgetData) }
    private var loading: Bool { live == nil && !demo && failure == nil }
    private var shownFailure: WidgetFailure? { demo ? nil : failure }
    private var target: String {
        if let link, !link.isEmpty { return link }
        return config["href"]?.stringValue ?? ""
    }
    private var config: [String: JSONValue] { item.raw["widgetConfig"]?.objectValue ?? [:] }

    private var slots: [SummarySlot] {
        let configured = (config["slots"]?.arrayValue ?? []).compactMap(\.objectValue).prefix(3)
        let source: [[String: JSONValue]] = configured.isEmpty
            ? [["type": .string("cpu")], ["type": .string("ram")], ["type": .string("disk"), "primary": .string("/")]]
            : Array(configured)
        return source.enumerated().map { index, raw in
            let fallback = Self.slotDefaults[min(index, Self.slotDefaults.count - 1)]
            let picked = raw["color"]?.stringValue.flatMap(SummaryColor.rgb) ?? SummaryColor.rgb(fallback)!
            return SummarySlot(
                type: raw["type"]?.stringValue ?? "",
                primary: raw["primary"]?.stringValue ?? "/",
                secondary: raw["secondary"]?.stringValue,
                rgb: picked,
                sensorKey: Self.sensorKey(raw, remote: (config["statProvider"]?.stringValue ?? "system") != "system")
            )
        }
    }

    /// Same key as tempKey in the web widget.
    private static func sensorKey(_ raw: [String: JSONValue], remote: Bool) -> String {
        let named = remote ? raw["sensor"]?.stringValue : raw["localSensor"]?.stringValue
        if let named, !named.isEmpty { return named }
        if let zone = raw["thermalZone"]?.doubleValue, zone == zone.rounded() { return String(Int(zone)) }
        return "0"
    }

    private var showsNetwork: Bool {
        guard !small else { return false }
        let net = config["network"]?.objectValue
        return net?["enabled"]?.boolValue == true && (net?["mode"]?.stringValue ?? "speed") == "speed"
    }

    var body: some View {
        TimelineView(.periodic(from: start, by: Self.tickSeconds)) { context in
            let tick = context.date.timeIntervalSince1970
            let elapsed = max(0, context.date.timeIntervalSince(start))
            let speedAt = start.timeIntervalSince1970 + (elapsed / Self.speedSeconds).rounded(.down) * Self.speedSeconds
            let speed = live.map { SummaryDemo.Speed(download: $0.download, upload: $0.upload, failed: $0.speedFailed) }
                ?? (demo ? SummaryDemo.speed(at: speedAt) : SummaryDemo.Speed(download: nil, upload: nil))
            let readings = slots.enumerated().map { (index, slot) -> SlotReading in
                if let live { return liveReading(for: slot, index: index, from: live) }
                return demo ? reading(for: slot, at: tick) : placeholderReading(for: slot)
            }
            card(readings: readings, speed: speed)
        }
        .onAppear { seed() }
        .task(id: client?.baseURL) { await poll() }
        .announcesFailure(shownFailure, loaded: live != nil, name: item.label.isEmpty ? WidgetText.t("system-summary", "widget.label") : item.label)
    }

    private func card(readings: [SlotReading], speed: SummaryDemo.Speed) -> some View {
        let stale = shownFailure != nil && live != nil
        let design = HomeLayout.design(of: item.widgetSize)
        return ZStack(alignment: .bottom) {
            Group {
                if small {
                    smallContent(readings: readings)
                } else {
                    content(readings: readings, speed: speed)
                }
            }
            .redacted(reason: loading ? .placeholder : [])
            .staleData(stale)
            .opacity(shownFailure != nil && live == nil ? 0 : 1)
            if let shownFailure {
                WidgetFailureCaption(failure: shownFailure)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            }
        }
        .frame(width: design.width, height: design.height)
        .contentShape(.rect)
        .onTapGesture { open() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.label.isEmpty ? WidgetText.t("system-summary", "widget.label") : item.label)
        .accessibilityValue(spokenValue(readings: readings, speed: speed))
        .accessibilityAddTraits(target.isEmpty ? [] : .isLink)
        .accessibilityAction { open() }
    }

    private func open() {
        if !target.isEmpty, let url = URL(string: target) { openURL(url) }
    }

    private func spokenValue(readings: [SlotReading], speed: SummaryDemo.Speed) -> String {
        if loading { return String(localized: "Loading") }
        guard let shownFailure else { return spoken(readings: readings, speed: speed) }
        if live == nil { return shownFailure.line }
        return "\(spoken(readings: readings, speed: speed)) \(shownFailure.line)"
    }

    /// Leaves room for the failure line under the rows.
    private var captionRoom: CGFloat { shownFailure != nil && live != nil ? 18 : 0 }

    /// The web's size-small: one row per slot, the label and the figure, spaced evenly.
    private func smallContent(readings: [SlotReading]) -> some View {
        let side = CGFloat(HomeLayout.design(of: .small).height)
        let rowH: CGFloat = 28
        let avail = side - 32 - captionRoom
        let gap = max(0, (avail - CGFloat(readings.count) * rowH) / CGFloat(readings.count + 1))
        return VStack(spacing: gap) {
            ForEach(Array(readings.enumerated()), id: \.offset) { _, reading in
                HStack(spacing: 8) {
                    Text(Self.isolated(reading.label))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(reading.text)
                        .font(.system(size: Self.long(reading) ? 18 : 22, weight: .bold))
                        .tracking(-0.26)
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundStyle(SummaryColor.ink(reading.rgb, light: light))
                        .contentTransition(.numericText(value: reading.value ?? 0))
                        .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: reading.text)
                }
                .frame(height: rowH)
            }
        }
        .padding(.vertical, gap)
        .monospacedDigit()
        .environment(\.layoutDirection, .leftToRight)
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 16 + captionRoom)
        .frame(width: side, height: side, alignment: .topLeading)
    }

    private static func long(_ reading: SlotReading) -> Bool {
        reading.type == "procs" && (reading.value.map { $0.rounded() >= 10_000 } ?? false)
    }

    private func content(readings: [SlotReading], speed: SummaryDemo.Speed) -> some View {
        let rows = CGFloat(readings.count)
        let used = rows * 36.4 + (showsNetwork ? 13.13 : 0)
        let gaps = max(1, rows + (showsNetwork ? 1 : 0) - 1)
        let spacing = max(0, (134 - captionRoom - used) / gaps)
        return Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: spacing) {
            ForEach(Array(readings.enumerated()), id: \.offset) { index, reading in
                GridRow(alignment: .center) {
                    head(reading, sizer: index == 0)
                    graphic(reading)
                }
            }
            if showsNetwork {
                GridRow {
                    networkRow(speed)
                        .gridCellColumns(2)
                }
            }
        }
        .monospacedDigit()
        .environment(\.layoutDirection, .leftToRight)
        .padding(16)
        .padding(.bottom, 4 + captionRoom)
        .frame(width: HomeLayout.design(of: .medium).width, height: HomeLayout.design(of: .medium).height, alignment: .topLeading)
    }

    private func head(_ reading: SlotReading, sizer: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(Self.isolated(reading.label))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(secondaryInk)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 104, alignment: .leading)
                .frame(height: 14.4)
            Text(reading.text)
                .font(.system(size: 20, weight: .bold))
                .tracking(-0.45)
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(SummaryColor.ink(reading.rgb, light: light))
                .contentTransition(.numericText(value: reading.value ?? 0))
                .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: reading.text)
                .frame(height: 22)
            if sizer {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(sizerAges, id: \.self) { age in
                        Text(age)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                            .frame(maxWidth: 104, alignment: .leading)
                            .fixedSize()
                    }
                }
                .frame(height: 0)
                .hidden()
            }
        }
        .frame(minWidth: 56, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder
    private func graphic(_ reading: SlotReading) -> some View {
        if reading.type == "disk" {
            VStack(spacing: 4) {
                SummaryBar(share: reading.value ?? 0, height: 8, radius: 4, fill: fillColor(reading.rgb),
                           track: trackColor, edge: faintEdge(reading.rgb), animated: !reduceMotion)
                if let second = reading.secondValue {
                    SummaryBar(share: second, height: 4, radius: 2, fill: fillColor(reading.rgb).opacity(0.7),
                               track: trackColor, edge: faintEdge(reading.rgb), animated: !reduceMotion)
                }
            }
            .frame(maxWidth: .infinity)
        } else {
            SummaryColumns(values: reading.history, scale: reading.scale, fill: fillColor(reading.rgb),
                           track: trackColor, edge: faintEdge(reading.rgb))
                .frame(maxWidth: .infinity)
                .frame(height: 30)
        }
    }

    private func networkRow(_ speed: SummaryDemo.Speed) -> some View {
        HStack(spacing: 12) {
            if speed.failed {
                Text(Self.isolated(WidgetText.t("system-summary", "ui.testFailed")))
            } else {
                HStack(spacing: 2) {
                    SummaryArrow(up: false).frame(width: 11, height: 11)
                    Text(Self.isolated(Self.mbps(speed.download)))
                }
                HStack(spacing: 2) {
                    SummaryArrow(up: true).frame(width: 11, height: 11)
                    Text(Self.isolated(Self.mbps(speed.upload)))
                }
            }
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(secondaryInk)
        .lineLimit(1)
        .frame(height: 13.13)
    }

    private var secondaryInk: Color { .accessibleSecondary }

    private var trackColor: Color {
        light ? Color.black.opacity(0.07) : Color.white.opacity(0.12)
    }

    private func fillColor(_ rgb: SummaryColor.RGB) -> Color {
        SummaryColor.color(rgb.r, rgb.g, rgb.b)
    }

    private func faintEdge(_ rgb: SummaryColor.RGB) -> Color? {
        guard SummaryColor.cardContrast(rgb, light: light) < 1.5 else { return nil }
        return light ? Color.black.opacity(0.25) : Color.white.opacity(0.35)
    }

    private var refreshSeconds: Double {
        let seconds = config["refresh"]?.doubleValue ?? 10
        return [5.0, 10, 30, 60].contains(seconds) ? seconds : 10
    }

    private var refresh: Duration { .seconds(refreshSeconds) }

    /// The web's sizer: the longest hover ages, so the charts never shift.
    private var sizerAges: [String] {
        let longest = ((Double(Self.columnCount - 1) * refreshSeconds) / 60).rounded(.up)
        let format = RelativeDateTimeFormatter()
        format.locale = Locale(identifier: AppLanguage.code)
        format.unitsStyle = .short
        format.dateTimeStyle = .named
        return [59.0, 600, longest * 60].map { seconds in
            let s = seconds.rounded()
            return s < 60 ? format.localizedString(from: DateComponents(second: -Int(s)))
                : format.localizedString(from: DateComponents(minute: -Int((s / 60).rounded())))
        }
    }

    /// The web's <bdi> and dir="auto": the text takes its own direction from its first strong letter.
    private static func isolated(_ s: String) -> String { "\u{2068}\(s)\u{2069}" }

    /// Polls the server like the web widget: asks for the seeded past once,
    /// then appends one reading per poll to each slot's columns.
    private func seed() {
        guard live == nil, let raw = client?.cache.widget(LaunchCache.key(item.id, "live")) else { return }
        live = try? JSONDecoder().decode(SystemLive.self, from: raw)
    }

    private func poll() async {
        guard let client else { return }
        var state = SystemLive(columns: Self.columnCount)
        var seed = true
        var everOk = false
        var fails = 0
        var lastSpeed = Date.distantPast
        while !Task.isCancelled {
            do throws(ServerError) {
                let data = try await client.widgetData(id: item.id, endpoint: "system", query: seed ? ["seed": "1"] : [:])
                if let stats = try? JSONDecoder().decode(SystemStats.self, from: data) {
                    state.apply(stats, slots: slots, seed: seed)
                    link = stats.link
                    seed = false
                    everOk = true
                    fails = 0
                    failure = nil
                } else {
                    fails += 1
                    if !everOk || fails >= 2 { failure = WidgetFailure(kind: "upstream") }
                }
            } catch {
                fails += 1
                if !Task.isCancelled && (!everOk || fails >= 2) { failure = WidgetFailure(error) }
            }
            if showsNetwork, Date().timeIntervalSince(lastSpeed) >= 60,
               let data = try? await client.widgetData(id: item.id, endpoint: "speed"),
               let speed = try? JSONDecoder().decode(SpeedStats.self, from: data) {
                state.download = speed.download
                state.upload = speed.upload
                state.speedFailed = speed.failed == true
                lastSpeed = Date()
            }
            if everOk {
                live = state
                if let data = try? JSONEncoder().encode(state) { client.cache.saveWidget(data, LaunchCache.key(item.id, "live")) }
            }
            try? await Task.sleep(for: refresh)
        }
    }

    private func liveReading(for slot: SummarySlot, index: Int, from live: SystemLive) -> SlotReading {
        let label = SummaryDemo.label(slot.type)
        if slot.type == "disk" {
            let first = live.disks[slot.primary]
            let second = slot.secondary.flatMap { live.disks[$0] }
            return SlotReading(type: slot.type, label: label, rgb: slot.rgb, value: first,
                               text: Self.valueText(slot.type, first), secondValue: second,
                               history: [], scale: .percent,
                               firstTotal: live.diskTotals[slot.primary], secondName: slot.secondary,
                               secondTotal: slot.secondary.flatMap { live.diskTotals[$0] })
        }
        let history = index < live.history.count ? live.history[index] : Array(repeating: nil, count: Self.columnCount)
        let latest = history.last ?? nil
        return SlotReading(type: slot.type, label: label, rgb: slot.rgb, value: latest,
                           text: Self.valueText(slot.type, latest), secondValue: nil,
                           history: history, scale: SummaryScale.for(slot.type, history))
    }

    private func placeholderReading(for slot: SummarySlot) -> SlotReading {
        SlotReading(type: slot.type, label: SummaryDemo.label(slot.type), rgb: slot.rgb, value: nil,
                    text: Self.valueText("cpu", 50), secondValue: nil,
                    history: Array(repeating: nil, count: Self.columnCount), scale: .percent)
    }

    private func reading(for slot: SummarySlot, at tick: TimeInterval) -> SlotReading {
        let label = SummaryDemo.label(slot.type)
        if slot.type == "disk" {
            let first = min(SummaryDemo.diskShare(slot.primary), 100)
            let second = slot.secondary.map { min(SummaryDemo.diskShare($0), 100) }
            return SlotReading(type: slot.type, label: label, rgb: slot.rgb, value: first,
                               text: Self.valueText(slot.type, first), secondValue: second,
                               history: [], scale: .percent, secondName: slot.secondary)
        }
        guard SummaryDemo.hasCurve(slot.type) else {
            return SlotReading(type: slot.type, label: label, rgb: slot.rgb, value: nil, text: "\u{2014}",
                               secondValue: nil, history: Array(repeating: nil, count: Self.columnCount), scale: .percent)
        }
        let history: [Double?] = (0..<Self.columnCount).reversed().map { k in
            SummaryDemo.value(slot.type, at: tick - Double(k) * Self.tickSeconds)
        }
        let latest = history.last ?? nil
        return SlotReading(type: slot.type, label: label, rgb: slot.rgb, value: latest,
                           text: Self.valueText(slot.type, latest), secondValue: nil,
                           history: history, scale: SummaryScale.for(slot.type, history))
    }

    private func spoken(readings: [SlotReading], speed: SummaryDemo.Speed) -> String {
        var parts: [String] = []
        for reading in readings {
            if reading.type == "disk" {
                if let value = reading.value {
                    let size = Self.sizeSpoken(reading.firstTotal, value).map { " (\($0))" } ?? ""
                    parts.append("\(reading.label) \(reading.text)\(size)")
                }
                if let value = reading.secondValue {
                    let size = Self.sizeSpoken(reading.secondTotal, value).map { " (\($0))" } ?? ""
                    parts.append("\(reading.secondName ?? "") \(Self.valueText("disk", value))\(size)")
                }
                continue
            }
            if reading.value != nil { parts.append("\(reading.label) \(reading.text)") }
        }
        if showsNetwork {
            if speed.failed {
                parts.append(WidgetText.t("system-summary", "sr.testFailed"))
            } else {
                if speed.download != nil { parts.append(WidgetText.t("system-summary", "sr.download", ["value": Self.mbps(speed.download)])) }
                if speed.upload != nil { parts.append(WidgetText.t("system-summary", "sr.upload", ["value": Self.mbps(speed.upload)])) }
            }
        }
        return parts.formatted(.list(type: .and, width: .narrow).locale(Locale(identifier: AppLanguage.code)))
    }

    private static func valueText(_ type: String, _ value: Double?) -> String {
        guard let value else { return "\u{2014}" }
        switch type {
        case "temp":
            let style = Measurement<UnitTemperature>.FormatStyle(
                width: .abbreviated, locale: AppLanguage.numberLocale, usage: .asProvided, hidesScaleName: false,
                numberFormatStyle: FloatingPointFormatStyle<Double>(locale: AppLanguage.numberLocale).precision(.fractionLength(0)))
            return Measurement(value: value.rounded(.toNearestOrAwayFromZero), unit: UnitTemperature.celsius).formatted(style)
        case "procs": return WidgetText.number(Int(value.rounded(.toNearestOrAwayFromZero)))
        default:
            return (min(value, 100) / 100).formatted(
                .percent.precision(.fractionLength(0...0)).rounded(rule: .toNearestOrAwayFromZero).locale(AppLanguage.numberLocale))
        }
    }

    /// The web's fixed(): this many decimals and no grouping, in the language's digits.
    private static func fixed(_ value: Double, _ digits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(digits)).grouping(.never)
            .rounded(rule: .toNearestOrAwayFromZero).locale(AppLanguage.numberLocale))
    }

    private static func mbps(_ value: Double?) -> String {
        guard let value else { return WidgetText.t("system-summary", "ui.noData") }
        return value >= 1000
            ? WidgetText.t("system-summary", "ui.gbps", ["value": fixed(value / 1000, 1)])
            : WidgetText.t("system-summary", "ui.mbps", ["value": fixed(value, 0)])
    }

    /// The web's sizeSpoken. totalGb counts binary gigabytes.
    private static func sizeSpoken(_ totalGb: Double?, _ pct: Double) -> String? {
        guard let totalGb, totalGb.isFinite, totalGb > 0 else { return nil }
        let bytes = totalGb * 1_073_741_824
        let used = pct / 100 * bytes
        let units: [UnitInformationStorage] = [.gigabytes, .terabytes, .petabytes]
        var k = 0
        while k < units.count - 1 && bytes >= pow(1000, Double(k + 4)) { k += 1 }
        var digits = k == 0 ? 0 : 1
        let scaled = bytes / pow(1000, Double(k + 3))
        let factor = pow(10, Double(digits))
        if k < units.count - 1 && ((scaled * factor).rounded() / factor) >= 1000 {
            k += 1
            digits = 1
        }
        let unit = units[k]
        let divisor = pow(1000, Double(k + 3))
        let style = Measurement<UnitInformationStorage>.FormatStyle(
            width: .abbreviated, locale: AppLanguage.numberLocale, usage: .asProvided,
            numberFormatStyle: FloatingPointFormatStyle<Double>(locale: AppLanguage.numberLocale).precision(.fractionLength(0...digits)))
        func text(_ n: Double) -> String { Measurement(value: n / divisor, unit: unit).formatted(style) }
        return WidgetText.t("system-summary", "sr.diskSize", ["used": text(used), "total": text(bytes)])
    }
}

private struct SummarySlot {
    let type: String
    let primary: String
    let secondary: String?
    let rgb: SummaryColor.RGB
    var sensorKey = "0"
}

private struct SlotReading {
    let type: String
    let label: String
    let rgb: SummaryColor.RGB
    let value: Double?
    let text: String
    let secondValue: Double?
    let history: [Double?]
    let scale: SummaryScale
    var firstTotal: Double? = nil
    var secondName: String? = nil
    var secondTotal: Double? = nil
}

private struct SummaryScale {
    var min: Double
    var max: Double
    var dimAtOrBelow: Double?

    static let percent = SummaryScale(min: 0, max: 100, dimAtOrBelow: nil)

    static func `for`(_ type: String, _ values: [Double?]) -> SummaryScale {
        guard type == "procs" else { return .percent }
        let nums = values.compactMap { $0 }
        guard let lo = nums.min(), let hi = nums.max() else { return .percent }
        if hi == lo { return SummaryScale(min: lo - 1, max: hi + 1, dimAtOrBelow: nil) }
        let mean = nums.reduce(0, +) / Double(nums.count)
        return SummaryScale(min: lo - (hi - lo) * 12 / 88, max: hi, dimAtOrBelow: mean)
    }
}

private struct SummaryColumns: View {
    let values: [Double?]
    let scale: SummaryScale
    let fill: Color
    let track: Color
    let edge: Color?

    var body: some View {
        GeometryReader { proxy in
            let count = max(values.count, 1)
            let slotWidth = (proxy.size.width + 3) / CGFloat(count)
            let height = proxy.size.height
            HStack(spacing: 0) {
                ForEach(values.indices, id: \.self) { index in
                    column(values[index], height: height)
                        .padding(.horizontal, 1.5)
                        .frame(width: slotWidth)
                }
            }
            .frame(width: proxy.size.width + 3)
            .offset(x: -1.5)
        }
    }

    private func column(_ value: Double?, height: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 3, style: .circular)
        return ZStack(alignment: .bottom) {
            shape.fill(track)
            if let value {
                let span = scale.max > scale.min ? scale.max - scale.min : 100
                let share = Swift.max(0, Swift.min(1, (value - scale.min) / span))
                let dim = scale.dimAtOrBelow.map { value <= $0 } ?? false
                shape
                    .fill(fill)
                    .overlay {
                        if let edge { shape.strokeBorder(edge, lineWidth: 1) }
                    }
                    .frame(height: Swift.max(2, CGFloat(share) * height))
                    .opacity(dim ? 0.45 : 1)
            }
        }
        .clipShape(shape)
    }
}

private struct SummaryBar: View {
    let share: Double
    let height: CGFloat
    let radius: CGFloat
    let fill: Color
    let track: Color
    let edge: Color?
    let animated: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .circular)
        let pct = CGFloat(max(0, min(100, share)) / 100)
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                shape.fill(track)
                if let edge {
                    shape
                        .fill(fill)
                        .overlay { shape.strokeBorder(edge, lineWidth: 1) }
                        .frame(width: proxy.size.width * pct)
                } else {
                    shape
                        .fill(fill)
                        .offset(x: proxy.size.width * (pct - 1))
                }
            }
            .clipShape(shape)
            .animation(animated ? .timingCurve(0.23, 1, 0.32, 1, duration: 0.4) : nil, value: pct)
        }
        .frame(height: height)
    }
}

private struct SummaryArrow: Shape {
    let up: Bool

    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        if up {
            path.move(to: p(12, 20)); path.addLine(to: p(12, 5))
            path.move(to: p(6, 11)); path.addLine(to: p(12, 5)); path.addLine(to: p(18, 11))
        } else {
            path.move(to: p(12, 4)); path.addLine(to: p(12, 19))
            path.move(to: p(6, 13)); path.addLine(to: p(12, 19)); path.addLine(to: p(18, 13))
        }
        return path.strokedPath(StrokeStyle(lineWidth: 2.4 * s, lineCap: .round, lineJoin: .round))
    }
}

private enum SummaryDemo {
    struct Speed {
        let download: Double?
        let upload: Double?
        var failed = false
    }

    private static let noise = 0.04
    private static let curves: [String: (period: Double, min: Double, max: Double, phase: Double, decimals: Int)] = [
        "cpu": (40, 8, 46, 0, 0),
        "iowait": (55, 0.2, 2.4, 1, 1),
        "ram": (90, 54, 68, 0, 0),
        "temp": (70, 44, 53, 2, 0),
        "procs": (120, 306, 334, 0, 0),
    ]

    static func hasCurve(_ type: String) -> Bool { curves[type] != nil }

    static func label(_ type: String) -> String {
        switch type {
        case "cpu": WidgetText.t("system-summary", "slots.type.opt.cpu")
        case "ram": WidgetText.t("system-summary", "slots.type.opt.ram")
        case "temp": WidgetText.t("system-summary", "slots.type.opt.temp")
        case "disk": WidgetText.t("system-summary", "row.disk")
        case "iowait": WidgetText.t("system-summary", "slots.type.opt.iowait")
        case "procs": WidgetText.t("system-summary", "slots.type.opt.procs")
        default: type
        }
    }

    static func waveAt(_ t: Double, _ period: Double, _ lo: Double, _ hi: Double, _ phase: Double = 0) -> Double {
        let mid = (lo + hi) / 2
        let amp = (hi - lo) / 2
        let n = sin(t / 3) * noise
        return mid + amp * ((1 - noise) * sin((t / period) * 2 * .pi + phase) + n)
    }

    static func round(_ v: Double, _ digits: Int) -> Double {
        let f = pow(10, Double(digits))
        return (v * f).rounded(.toNearestOrAwayFromZero) / f
    }

    static func value(_ type: String, at t: Double) -> Double? {
        guard let c = curves[type] else { return nil }
        return round(waveAt(t, c.period, c.min, c.max, c.phase), c.decimals)
    }

    static func diskShare(_ mount: String) -> Double {
        mount == "/" ? 61.4 : 78.2
    }

    static func speed(at t: Double) -> Speed {
        Speed(download: round(waveAt(t, 900, 380, 520), 1), upload: round(waveAt(t, 1100, 32, 48), 1))
    }
}

private enum SummaryColor {
    struct RGB {
        var r: Double
        var g: Double
        var b: Double
    }

    static func color(_ r: Double, _ g: Double, _ b: Double) -> Color {
        Color(.sRGB, red: r / 255, green: g / 255, blue: b / 255, opacity: 1)
    }

    static func rgb(_ value: String) -> RGB? {
        var s = value.trimmingCharacters(in: .whitespaces)
        guard s.hasPrefix("#") else { return nil }
        s.removeFirst()
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        guard s.count == 6 || s.count == 8, let n = UInt32(s.prefix(6), radix: 16) else { return nil }
        return RGB(r: Double((n >> 16) & 0xFF), g: Double((n >> 8) & 0xFF), b: Double(n & 0xFF))
    }

    private static func lin(_ v: Double) -> Double {
        v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }

    private static func lum(_ c: RGB) -> Double {
        0.2126 * lin(c.r / 255) + 0.7152 * lin(c.g / 255) + 0.0722 * lin(c.b / 255)
    }

    private static func cardLum(light: Bool) -> Double {
        light ? lum(RGB(r: 255, g: 255, b: 255)) : lum(RGB(r: 28, g: 28, b: 30))
    }

    static func cardContrast(_ c: RGB, light: Bool) -> Double {
        let a = lum(c) + 0.05
        let b = cardLum(light: light) + 0.05
        return max(a, b) / min(a, b)
    }

    static func ink(_ c: RGB, light: Bool, minimum: Double = 4.5) -> Color {
        let card = cardLum(light: light) + 0.05
        func ratio(_ x: RGB) -> Double { light ? card / (lum(x) + 0.05) : (lum(x) + 0.05) / card }
        var x = c
        var k = 0
        while k < 40 && ratio(x) < minimum {
            if light {
                x = RGB(r: x.r * 0.95, g: x.g * 0.95, b: x.b * 0.95)
            } else {
                x = RGB(r: x.r + (255 - x.r) * 0.08, g: x.g + (255 - x.g) * 0.08, b: x.b + (255 - x.b) * 0.08)
            }
            k += 1
        }
        return color(x.r.rounded(), x.g.rounded(), x.b.rounded())
    }
}

nonisolated private struct SystemStats: Decodable, Sendable {
    struct Disk: Decodable, Sendable {
        let mount: String
        let usedPct: Double?
        let totalGb: Double?
    }
    struct Past: Decodable, Sendable {
        let cpu: [Double?]?
        let ram: [Double?]?
        let iowait: [Double?]?
        let procs: [Double?]?
        let temps: [String: [Double?]]?
    }
    let cpu: Double?
    let ram: Double?
    let iowait: Double?
    let procs: Double?
    let temp: Double?
    let temps: [String: Double]?
    let disks: [Disk]?
    let history: Past?
    let link: String?
}

nonisolated private struct SpeedStats: Decodable, Sendable {
    let download: Double?
    let upload: Double?
    let failed: Bool?
}

private struct SystemLive: Codable {
    var history: [[Double?]] = []
    var disks: [String: Double] = [:]
    var diskTotals: [String: Double] = [:]
    var download: Double?
    var speedFailed = false
    var upload: Double?
    let columns: Int

    init(columns: Int) {
        self.columns = columns
    }

    private static func reading(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0 else { return nil }
        return value
    }

    private static func tempKey(_ slot: SummarySlot) -> String { slot.sensorKey }

    mutating func apply(_ stats: SystemStats, slots: [SummarySlot], seed: Bool) {
        disks = [:]
        diskTotals = [:]
        for disk in stats.disks ?? [] {
            if let pct = Self.reading(disk.usedPct) { disks[disk.mount] = min(pct, 100) }
            if let total = Self.reading(disk.totalGb), total > 0 { diskTotals[disk.mount] = total }
        }
        while history.count < slots.count { history.append(Array(repeating: nil, count: columns)) }
        for (index, slot) in slots.enumerated() where slot.type != "disk" {
            if seed, history[index].allSatisfy({ $0 == nil }), let past = Self.past(for: slot, in: stats.history), !past.isEmpty {
                let tail = Array(past.suffix(columns - 1))
                history[index] = Array(repeating: nil, count: columns - tail.count) + tail
            }
            history[index].append(Self.value(for: slot, in: stats))
            history[index].removeFirst()
        }
    }

    private static func past(for slot: SummarySlot, in past: SystemStats.Past?) -> [Double?]? {
        switch slot.type {
        case "cpu": past?.cpu
        case "ram": past?.ram
        case "iowait": past?.iowait
        case "procs": past?.procs
        case "temp": past?.temps?[tempKey(slot)]
        default: nil
        }
    }

    private static func value(for slot: SummarySlot, in stats: SystemStats) -> Double? {
        switch slot.type {
        case "cpu": reading(stats.cpu)
        case "ram": reading(stats.ram)
        case "iowait": reading(stats.iowait)
        case "procs": reading(stats.procs)
        case "temp": reading(stats.temps?[tempKey(slot)] ?? stats.temp)
        default: nil
        }
    }
}
