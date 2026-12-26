import SwiftUI

struct SystemSummaryWidget: View {
    let item: Item

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now
    @State private var live: SystemLive?
    @Environment(\.serverClient) private var client

    private static let columnCount = 24
    private static let tickSeconds = 10.0
    private static let speedSeconds = 60.0
    private static let slotDefaults = ["#FF375F", "#30D158", "#00D2E0"]

    private var light: Bool { colorScheme == .light }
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
        let net = config["network"]?.objectValue
        return net?["enabled"]?.boolValue == true && (net?["mode"]?.stringValue ?? "speed") == "speed"
    }

    var body: some View {
        TimelineView(.periodic(from: start, by: Self.tickSeconds)) { context in
            let tick = context.date.timeIntervalSince1970
            let elapsed = max(0, context.date.timeIntervalSince(start))
            let speedAt = start.timeIntervalSince1970 + (elapsed / Self.speedSeconds).rounded(.down) * Self.speedSeconds
            let speed = live.map { SummaryDemo.Speed(download: $0.download ?? 0, upload: $0.upload ?? 0) } ?? SummaryDemo.speed(at: speedAt)
            let readings = slots.enumerated().map { index, slot in
                live.map { liveReading(for: slot, index: index, from: $0) } ?? reading(for: slot, at: tick)
            }
            content(readings: readings, speed: speed)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(item.label.isEmpty ? "System" : item.label)
                .accessibilityValue(spoken(readings: readings, speed: speed))
        }
        .task(id: client?.baseURL) { await poll() }
    }

    private func content(readings: [SlotReading], speed: SummaryDemo.Speed) -> some View {
        let rows = CGFloat(readings.count)
        let used = rows * 36.4 + (showsNetwork ? 13.13 : 0)
        let gaps = max(1, rows + (showsNetwork ? 1 : 0) - 1)
        let spacing = max(0, (134 - used) / gaps)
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
        .padding(.bottom, 4)
        .frame(width: 360, height: 170, alignment: .topLeading)
    }

    private func head(_ reading: SlotReading, sizer: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(reading.label)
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
                    ForEach(["59 sec. ago", "10 min. ago", "4 min. ago"], id: \.self) { age in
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
            HStack(spacing: 2) {
                SummaryArrow(up: false).frame(width: 11, height: 11)
                Text(Self.mbps(speed.download))
            }
            HStack(spacing: 2) {
                SummaryArrow(up: true).frame(width: 11, height: 11)
                Text(Self.mbps(speed.upload))
            }
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(secondaryInk)
        .lineLimit(1)
        .frame(height: 13.13)
    }

    private var secondaryInk: Color {
        if contrast == .increased {
            return light ? SummaryColor.color(0x3C, 0x3C, 0x43) : SummaryColor.color(0xEB, 0xEB, 0xF5)
        }
        return light ? SummaryColor.color(0x6C, 0x6C, 0x70) : SummaryColor.color(0x8E, 0x8E, 0x93)
    }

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

    private var refresh: Duration {
        let seconds = config["refresh"]?.doubleValue ?? 10
        return .seconds([5.0, 10, 30, 60].contains(seconds) ? seconds : 10)
    }

    /// Polls the server like the web widget: asks for the seeded past once,
    /// then appends one reading per poll to each slot's columns.
    private func poll() async {
        guard let client else { return }
        var state = SystemLive(columns: Self.columnCount)
        var seed = true
        var lastSpeed = Date.distantPast
        while !Task.isCancelled {
            if let data = try? await client.widgetData(id: item.id, endpoint: "system", query: seed ? ["seed": "1"] : [:]),
               let stats = try? JSONDecoder().decode(SystemStats.self, from: data) {
                state.apply(stats, slots: slots, seed: seed)
                seed = false
            }
            if showsNetwork, Date().timeIntervalSince(lastSpeed) >= 60,
               let data = try? await client.widgetData(id: item.id, endpoint: "speed"),
               let speed = try? JSONDecoder().decode(SpeedStats.self, from: data) {
                state.download = speed.download
                state.upload = speed.upload
                lastSpeed = Date()
            }
            live = state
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
                               history: [], scale: .percent)
        }
        let history = index < live.history.count ? live.history[index] : Array(repeating: nil, count: Self.columnCount)
        let latest = history.last ?? nil
        return SlotReading(type: slot.type, label: label, rgb: slot.rgb, value: latest,
                           text: Self.valueText(slot.type, latest), secondValue: nil,
                           history: history, scale: SummaryScale.for(slot.type, history))
    }

    private func reading(for slot: SummarySlot, at tick: TimeInterval) -> SlotReading {
        let label = SummaryDemo.label(slot.type)
        if slot.type == "disk" {
            let first = min(SummaryDemo.diskShare(slot.primary), 100)
            let second = slot.secondary.map { min(SummaryDemo.diskShare($0), 100) }
            return SlotReading(type: slot.type, label: label, rgb: slot.rgb, value: first,
                               text: Self.valueText(slot.type, first), secondValue: second,
                               history: [], scale: .percent)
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
            guard let value = reading.value else { continue }
            switch reading.type {
            case "temp": parts.append("\(reading.label) \(Int(value.rounded())) degrees")
            case "procs": parts.append("\(reading.label) \(Int(value.rounded()))")
            default: parts.append("\(reading.label) \(Int(min(value, 100).rounded())) percent")
            }
        }
        if showsNetwork {
            parts.append("download \(Self.spokenRate(speed.download))")
            parts.append("upload \(Self.spokenRate(speed.upload))")
        }
        return parts.joined(separator: ", ")
    }

    private static func valueText(_ type: String, _ value: Double?) -> String {
        guard let value else { return "\u{2014}" }
        switch type {
        case "temp": return "\(Int(value.rounded()))\u{00B0}"
        case "procs": return Int(value.rounded()).formatted()
        default: return "\(Int(min(value, 100).rounded()))%"
        }
    }

    private static func mbps(_ value: Double) -> String {
        value >= 1000
            ? String(format: "%.1f Gbps", value / 1000)
            : "\(Int(value.rounded())) Mbps"
    }

    private static func spokenRate(_ value: Double) -> String {
        value >= 1000
            ? String(format: "%.1f gigabits per second", value / 1000)
            : "\(Int(value.rounded())) megabits per second"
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
        let download: Double
        let upload: Double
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
        case "cpu": "CPU"
        case "ram": "RAM"
        case "temp": "Temperature"
        case "disk": "Disk"
        case "iowait": "IO Wait"
        case "procs": "Processes"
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
}

nonisolated private struct SpeedStats: Decodable, Sendable {
    let download: Double?
    let upload: Double?
}

private struct SystemLive {
    var history: [[Double?]] = []
    var disks: [String: Double] = [:]
    var download: Double?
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
        for disk in stats.disks ?? [] {
            if let pct = Self.reading(disk.usedPct) { disks[disk.mount] = min(pct, 100) }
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
