import SwiftUI

/// The web's disk-health widget: a drive enclosure with one bay per drive,
/// each with a status light; a tap on a bay shows the drive, a second opens it.
struct DiskHealthWidget: View {
    let item: Item
    var preset: [String: JSONValue]? = nil

    @Environment(\.serverClient) private var client
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @Environment(\.layoutDirection) private var direction
    @Environment(\.colorSchemeContrast) private var contrast
    @AppStorage(PrefKey.demoWidgetData) private var demoWidgetData = false
    @State private var data: DiskData?
    @State private var failure: WidgetFailure?
    @State private var active: Int?
    @State private var tipSize: CGSize = .zero
    @State private var settle: Task<Void, Never>?

    init(item: Item, preset: [String: JSONValue]? = nil) {
        self.item = item
        self.preset = preset
        _data = State(initialValue: preset.map(DiskData.init))
    }

    private var medium: Bool { item.widgetSize != .small }
    private var bayCount: Int { medium ? 10 : 4 }
    private var stale: Bool { failure != nil && data != nil }

    var body: some View {
        let design = HomeLayout.design(of: item.widgetSize)
        let bays = slots()
        let failed = bays.enumerated().compactMap { i, d in d.map { $0.failed ? i + 1 : nil } ?? nil }
        ZStack(alignment: .topLeading) {
            panel(bays, failed: failed, width: design.width)
                .staleData(failure != nil)
            if let failure, data != nil {
                WidgetFailureCaption(failure: failure)
                    .lineLimit(1)
                    .padding(.leading, 18)
                    .padding(.trailing, 58)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            } else if let failure, data == nil {
                WidgetFailureCaption(failure: failure)
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let data, data.bays.isEmpty {
                WidgetFailureCaption(glyph: nil, line: WidgetText.t("disk-health", "ui.noDrives"), center: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let i = active, let d = bays[i] { tip(d, bay: i, in: design, nums: failed.isEmpty) }
        }
        .frame(width: design.width, height: design.height)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(WidgetText.t("disk-health", "ui.diskHealth"))
        .onAppear { seed() }
        .task(id: "\(client?.baseURL.absoluteString ?? "")|\(demoWidgetData)") { await poll() }
        .announcesFailure(failure, loaded: data != nil, name: item.label.isEmpty ? WidgetText.t("disk-health", "widget.label") : item.label)
    }

    private func slots() -> [DiskData.Bay?] {
        let list = data?.bays ?? []
        return (0..<bayCount).map { $0 < list.count ? list[$0] : nil }
    }

    // MARK: Layout

    private func leftWidth(_ width: CGFloat) -> CGFloat { width - 7 - 9 - 8 - 34 }

    private func panel(_ bays: [DiskData.Bay?], failed: [Int], width: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(spacing: 0) {
                enclosure(bays)
                if stale {
                    Color.clear.frame(height: 16)
                } else if failed.isEmpty {
                    HStack(spacing: 0) {
                        ForEach(0..<bayCount, id: \.self) { i in
                            Text(WidgetText.number(i + 1))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color.accessibleSecondary)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.top, 3)
                    .padding(.horizontal, 4)
                    .frame(height: 16)
                    .accessibilityHidden(true)
                } else {
                    HStack(spacing: 5) {
                        Circle().fill(hex(0xFF4245)).frame(width: 6, height: 6)
                        Text(WidgetText.t("disk-health", "ui.baysFailed", [
                            "count": failed.count,
                            "list": failed.map { WidgetText.number($0) }.formatted(.list(type: .and).locale(Locale(identifier: AppLanguage.code))),
                        ]))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.top, 5)
                    .padding(.horizontal, 2)
                    .frame(height: 18.2, alignment: .bottom)
                }
            }
            .frame(width: leftWidth(width))
            sideStrip
        }
        .padding(.leading, 16)
        .padding(.top, 16)
        .padding(.bottom, 16)
    }

    private func enclosure(_ bays: [DiskData.Bay?]) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<bayCount, id: \.self) { i in bay(bays[i], index: i) }
        }
        .padding(medium ? 2 : 1.5)
        .background(hex(0x1C1C1E), in: ContainerRelativeShape())
        .background(hex(0x1C1C1E), in: ContainerRelativeShape().inset(by: -2))
        .frame(maxHeight: .infinity)
    }

    private func bay(_ d: DiskData.Bay?, index i: Int) -> some View {
        let loading = data == nil
        let border: CGFloat = medium ? 1 : 1.5
        let radius: CGFloat = (medium ? 8 : 8.5) - border
        let up = active == i && d?.unread == false
        let fill: Color = loading ? hex(0x3A3A3C) : up ? hex(0x48484A)
            : d == nil || d!.unread ? hex(0x2C2C2E) : hex(0x3A3A3C)
        let shape = RoundedRectangle(cornerRadius: radius)
        return ZStack(alignment: .top) {
            shape.fill(fill)
            if let d, d.unread { shape.strokeBorder(.white.opacity(0.22), lineWidth: 1.5) }
            if up { shape.strokeBorder(.white.opacity(0.06), lineWidth: 1) }
            if !loading, let d {
                led(d).padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: !medium ? .center : direction == .rightToLeft ? .bottom : .top) {
            if !loading, let d {
                Text(d.shortName)
                    .font(.system(size: 11, weight: .medium))
                    .kerning(0.88)
                    .foregroundStyle(contrast == .increased ? hex(0xEBEBF5) : .white.opacity(d.unread ? 0.5 : 0.62))
                    .lineLimit(1)
                    .fixedSize()
                    .rotationEffect(.degrees(90))
                    .padding(direction == .rightToLeft ? .bottom : .top, medium ? 18 + nameHalf(d.shortName) : 0)
                    .environment(\.layoutDirection, .leftToRight)
            }
        }
        .clipShape(shape)
        .shadow(color: up ? .black.opacity(0.55) : .clear, radius: 8, y: 6)
        .scaleEffect(up && !reduceMotion ? 1.04 : 1)
        .animation(reduceMotion ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.15), value: up)
        .padding(border)
        .zIndex(up ? 3 : 0)
        .opacity(loading ? 0.45 : 1)
        .contentShape(.rect)
        .onTapGesture { tap(i) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(d, index: i))
        .accessibilityAddTraits(canOpen(d) ? .isButton : .isImage)
        .accessibilityAction { open(i) }
    }

    /// Half of the name's length, so a top-aligned rotated name starts 18 pt down.
    private func nameHalf(_ s: String) -> CGFloat {
        let w = (s as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: 11, weight: .medium), .kern: 0.88]).width
        return w / 2 - 6.5
    }

    @ViewBuilder private func led(_ d: DiskData.Bay) -> some View {
        if d.unread {
            Circle().strokeBorder(hex(0x8E8E93), lineWidth: 1.5).frame(width: 6, height: 6)
        } else {
            Circle().fill(d.ledColor ?? .black.opacity(0.42)).frame(width: 6, height: 6)
        }
    }

    private var sideStrip: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().fill(hex(0x2C2C2E))
                Circle().strokeBorder(.white.opacity(0.08), lineWidth: 1)
                Canvas { ctx, size in
                    let k = size.width / 12
                    var p = Path()
                    p.move(to: CGPoint(x: 6 * k, y: 1 * k))
                    p.addLine(to: CGPoint(x: 6 * k, y: 4.2 * k))
                    var arc = Path()
                    let c = CGPoint(x: 6 * k, y: 6.45 * k)
                    arc.addArc(center: c, radius: 4.3 * k, startAngle: .degrees(-121.5), endAngle: .degrees(-58.5), clockwise: true)
                    let style = StrokeStyle(lineWidth: 1.3 * k, lineCap: .round)
                    ctx.stroke(p, with: .color(.white.opacity(0.6)), style: style)
                    ctx.stroke(arc, with: .color(.white.opacity(0.6)), style: style)
                }
                .frame(width: 8, height: 8)
            }
            .frame(width: 14, height: 14)
            RoundedRectangle(cornerRadius: 2.5)
                .fill(hex(0x1C1C1E))
                .overlay { RoundedRectangle(cornerRadius: 2.5).strokeBorder(.white.opacity(0.05), lineWidth: 1) }
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2).fill(hex(0x0091FF)).frame(width: 2.5).padding(.vertical, 2).padding(.leading, 2)
                }
                .frame(width: 8, height: 13)
                .environment(\.layoutDirection, .leftToRight)
            Spacer(minLength: 0)
            Circle().fill(data != nil && failure == nil ? hex(0x30D158) : hex(0x3A3A3C))
                .frame(width: 4.5, height: 4.5)
                .padding(.bottom, 2)
        }
        .padding(.top, 1)
        .frame(width: 34)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .leading) { Rectangle().fill(.black.opacity(0.55)).frame(width: 1) }
        .accessibilityHidden(true)
    }

    private func tip(_ d: DiskData.Bay, bay i: Int, in design: (width: Double, height: Double), nums: Bool) -> some View {
        let lw = leftWidth(design.width)
        let inner = lw - (medium ? 4 : 3)
        let slot = inner / CGFloat(bayCount)
        let fromStart = 16 + (medium ? 2 : 1.5) + slot * (CGFloat(i) + 0.5)
        let bayX = direction == .rightToLeft ? design.width - fromStart : fromStart
        let bayTop: CGFloat = 16 + (medium ? 2 : 1.5)
        let bayBottom = design.height - 16 - (nums ? 16 : 18.2) - (medium ? 2 : 1.5)
        var top = bayTop - tipSize.height - 6
        if top < 4 { top = bayBottom + 6 }
        if top + tipSize.height > design.height - 4 { top = design.height - tipSize.height - 8 }
        top = max(4, top)
        let left = max(4, min(bayX - tipSize.width / 2, design.width - tipSize.width - 4))
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                if d.unread {
                    Circle().strokeBorder(hex(0x8E8E93), lineWidth: 1.5).frame(width: 7, height: 7)
                } else {
                    Circle().fill(d.ledColor ?? hex(0x3A3A3C)).frame(width: 7, height: 7)
                }
                Text(d.unread && d.fullName.isEmpty ? WidgetText.t("disk-health", "ui.bay", ["n": i + 1]) : d.fullName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            ForEach(d.unread ? [WidgetText.t("disk-health", "ui.notReporting")] : d.metaLines, id: \.self) { line in
                Text(line)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.accessibleSecondary)
                    .padding(.leading, 13)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 10)
        .background {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(.sRGB, red: 20 / 255, green: 20 / 255, blue: 22 / 255, opacity: 0.96))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.1), lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.55), radius: 9, y: 6)
        }
        .frame(maxWidth: design.width - 8, alignment: .leading)
        .fixedSize()
        .environment(\.layoutDirection, direction)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { tipSize = $0 }
        .offset(x: left, y: top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.layoutDirection, .leftToRight)
        .transition(.opacity.combined(with: .offset(y: reduceMotion ? 0 : 2)))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Behaviour

    private func spoken(_ d: DiskData.Bay?, index i: Int) -> String {
        if data == nil { return WidgetText.t("disk-health", "ui.bayLoading", ["n": i + 1]) }
        guard let d else { return WidgetText.t("disk-health", "ui.bayEmpty", ["n": i + 1]) }
        let bay = WidgetText.t("disk-health", "ui.bay", ["n": i + 1])
        if d.unread { return "\(bay): \(WidgetText.t("disk-health", "ui.notReporting"))" }
        var s = "\(bay): \(d.shortName)"
        if let free = d.freeText { s += ", " + free } else if let cap = d.capacityText { s += ", " + cap }
        return s + ", " + d.statusText
    }

    /// The web's twoTap: the first tap shows the drive, a second opens it.
    private func tap(_ i: Int) {
        guard let d = slots()[i] else { return }
        settle?.cancel()
        if active == i {
            withAnimation(.easeOut(duration: 0.13)) { active = nil }
            open(i)
            return
        }
        withAnimation(.easeOut(duration: 0.13)) { active = i }
        _ = d
        settle = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.13)) { active = nil } }
        }
    }

    private func canOpen(_ d: DiskData.Bay?) -> Bool {
        guard let data, let d else { return false }
        return !d.unread && !data.href.isEmpty
    }

    private func open(_ i: Int) {
        guard let data, let d = slots()[i], !d.unread, !data.href.isEmpty else { return }
        var link = data.href
        if data.provider == "scrutiny", let id = d.deviceID, !id.isEmpty {
            link = link.replacing(/\/+$/, with: "") + "/web/device/" + (id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? id)
        }
        if let url = URL(string: link) { openURL(url) }
    }

    private func seed() {
        guard preset == nil, data == nil, let raw = client?.cache.widget(LaunchCache.key(item.id, "disk-health")), let value = try? JSONDecoder().decode(JSONValue.self, from: raw) else { return }
        if let o = value.objectValue { data = DiskData(o) }
    }

    private func poll() async {
        if preset != nil { return }
        guard let client else { data = DiskData.demo; return }
        var everOk = false
        var fails = 0
        while !Task.isCancelled {
            do throws(ServerError) {
                let raw = try await client.widgetData(id: item.id, endpoint: "disk-health")
                if let o = try? JSONDecoder().decode(JSONValue.self, from: raw).objectValue {
                    data = DiskData(o)
                    failure = nil
                    everOk = true
                    fails = 0
                }
            } catch {
                fails += 1
                if demoWidgetData {
                    data = DiskData.demo
                    failure = nil
                } else if !everOk || fails >= 2 {
                    failure = WidgetFailure(error)
                }
            }
            try? await Task.sleep(for: .seconds(60))
        }
    }
}

nonisolated private func hex(_ v: UInt32, _ a: Double = 1) -> Color {
    Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255, opacity: a)
}

nonisolated private struct DiskData: Sendable {
    struct Bay: Sendable {
        let shortName: String
        let fullName: String
        let status: Int
        let hasSmart: Bool
        let temp: Double?
        let capacity: Double?
        let free: Double?
        let fsTotal: Double?
        let deviceID: String?
        let unread: Bool

        var failed: Bool { !unread && hasSmart && status != 0 }
        var ledColor: Color? { hasSmart ? (status == 0 ? hex(0x30D158) : hex(0xFF4245)) : nil }
        var statusText: String { WidgetText.t("disk-health", !hasSmart ? "ui.noSmart" : status == 0 ? "ui.healthy" : "ui.failed") }
        var capacityText: String? { capacity.flatMap { $0 > 0 ? DiskData.bytes($0) : nil } }
        var freeText: String? {
            free.map {
                WidgetText.t("disk-health", "ui.freeOf", [
                    "free": DiskData.bytes(max(0, $0)),
                    "size": fsTotal.flatMap { $0 > 0 ? DiskData.bytes($0) : nil } ?? "",
                ])
            }
        }
        var metaLines: [String] {
            var parts: [String] = []
            if free == nil, let cap = capacityText { parts.append(cap) }
            parts.append(statusText)
            if let temp { parts.append(DiskData.temperature(temp)) }
            let meta = parts.reduce("") { text, part in
                text.isEmpty ? part : WidgetText.t("disk-health", "ui.joined", ["text": text, "part": part])
            }
            return [meta] + (freeText.map { [$0] } ?? [])
        }
    }

    var bays: [Bay?]
    var href: String
    var provider: String

    init(_ o: [String: JSONValue]) {
        href = o["href"]?.stringValue ?? ""
        provider = o["provider"]?.stringValue ?? "scrutiny"
        bays = (o["bays"]?.arrayValue ?? []).map { v in
            guard let b = v.objectValue else { return nil }
            let device = b["device"]?.objectValue
            let label = device?["label"]?.stringValue ?? b["label"]?.stringValue ?? ""
            let dev = (b["device_name"]?.stringValue ?? "").replacing(/^\/dev\//, with: "")
            let short = dev.isEmpty ? label : dev
            let errored = b["error"].map { $0 != .null && $0 != .bool(false) && $0 != .string("") } ?? false
            return Bay(shortName: short, fullName: b["model_name"]?.stringValue ?? (label.isEmpty ? short : label),
                       status: Int(b["device_status"]?.doubleValue ?? 0), hasSmart: b["hasSmart"]?.boolValue ?? false,
                       temp: b["temp"]?.doubleValue, capacity: b["capacity"]?.doubleValue, free: b["free"]?.doubleValue,
                       fsTotal: b["fsTotal"]?.doubleValue, deviceID: b["device_id"]?.stringValue, unread: errored)
        }
    }

    /// The web's formatBytes with gigabytes to terabytes, one decimal under 10 TB.
    static func bytes(_ n: Double) -> String {
        var tb = n >= 1e12
        var value = tb ? n / 1e12 : n / 1e9
        if !tb && (value * 1).rounded() >= 1000 { tb = true; value = n / 1e12 }
        let digits = tb && value < 10 ? 1 : 0
        let style = Measurement<UnitInformationStorage>.FormatStyle(
            width: .abbreviated, locale: AppLanguage.numberLocale, usage: .asProvided,
            numberFormatStyle: FloatingPointFormatStyle<Double>(locale: AppLanguage.numberLocale).precision(.fractionLength(0...digits)))
        return Measurement(value: value, unit: tb ? UnitInformationStorage.terabytes : .gigabytes).formatted(style)
    }

    static func temperature(_ celsius: Double) -> String {
        let style = Measurement<UnitTemperature>.FormatStyle(
            width: .abbreviated, locale: AppLanguage.numberLocale, usage: .asProvided, hidesScaleName: false,
            numberFormatStyle: FloatingPointFormatStyle<Double>(locale: AppLanguage.numberLocale).precision(.fractionLength(0...1)))
        return Measurement(value: celsius, unit: UnitTemperature.celsius).formatted(style)
    }

    static let demo = DiskData([
        "provider": .string("scrutiny"),
        "bays": .array([
            .object(["device_name": .string("/dev/sda"), "model_name": .string("WDC WD80EFZZ"), "device_status": .number(0), "hasSmart": .bool(true), "temp": .number(34), "capacity": .number(8_001_563_222_016)]),
            .object(["device_name": .string("/dev/sdb"), "model_name": .string("WDC WD80EFZZ"), "device_status": .number(0), "hasSmart": .bool(true), "temp": .number(36), "capacity": .number(8_001_563_222_016), "free": .number(2_612_000_000_000), "fsTotal": .number(7_800_000_000_000)]),
            .object(["device_name": .string("/dev/sdc"), "model_name": .string("ST4000VN008"), "device_status": .number(2), "hasSmart": .bool(true), "temp": .number(41), "capacity": .number(4_000_787_030_016)]),
            .null,
            .object(["device_name": .string("/dev/nvme0n1"), "model_name": .string("Samsung 980 PRO"), "device_status": .number(0), "hasSmart": .bool(true), "temp": .number(45), "capacity": .number(1_000_204_886_016)]),
            .object(["device_name": .string("/dev/sde"), "model_name": .string("ST8000VN004"), "device_status": .number(0), "hasSmart": .bool(false), "capacity": .number(8_001_563_222_016)]),
            .object(["device_name": .string("/dev/sdf"), "error": .string("not reporting")]),
        ]),
    ])
}
