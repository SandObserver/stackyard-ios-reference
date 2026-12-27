import SwiftUI
import UIKit

/// The web's connections widget: a VPN status card, or a world map of where
/// each service's users connect from.
struct ConnectionsWidget: View {
    let item: Item

    private var config: [String: JSONValue] { item.raw["widgetConfig"]?.objectValue ?? [:] }

    var body: some View {
        if config["view"]?.stringValue == "vpn" || item.widgetSize == .small {
            VPNView(item: item)
        } else {
            ConnectionsMapView(item: item)
        }
    }
}

// MARK: Shared

private func hex(_ v: UInt32, _ a: Double = 1) -> Color {
    Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255, opacity: a)
}

/// The web's rgbOf: #rgb, #rrggbb, #rrggbbaa or rgb().
nonisolated func rgbOf(_ value: String?) -> [Double]? {
    let s = (value ?? "").trimmingCharacters(in: .whitespaces)
    if let m = s.wholeMatch(of: /#([0-9a-fA-F]{6})(?:[0-9a-fA-F]{2})?/) {
        let v = UInt32(m.1, radix: 16)!
        return [Double((v >> 16) & 0xFF), Double((v >> 8) & 0xFF), Double(v & 0xFF)]
    }
    if let m = s.wholeMatch(of: /#([0-9a-fA-F]{3})/) {
        return m.1.map { Double(UInt8(String([$0, $0]), radix: 16)!) }
    }
    if let m = s.wholeMatch(of: /rgb\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})\s*\)/) {
        return [m.1, m.2, m.3].map { min(255, Double($0)!) }
    }
    return nil
}

private func ct(_ key: String, _ vars: [String: Any] = [:]) -> String { WidgetText.t("connections", key, vars) }

/// The web's formatList: the interface language's list words.
private func joinedList(_ items: [String], plain: Bool = false) -> String {
    items.formatted(.list(type: .and, width: plain ? .narrow : .standard).locale(Locale(identifier: AppLanguage.code)))
}

/// The web's <bdi> and dir="auto": the text takes its own direction from its first strong letter.
private func isolated(_ s: String) -> String { "\u{2068}\(s)\u{2069}" }

/// The web's Intl.DisplayNames in the interface language.
private func regionName(_ cc: String) -> String {
    Locale(identifier: AppLanguage.code).localizedString(forRegionCode: cc) ?? cc
}

private func rgbColor(_ c: [Double], _ a: Double = 1) -> Color {
    Color(.sRGB, red: c[0] / 255, green: c[1] / 255, blue: c[2] / 255, opacity: a)
}

private func luminance(_ c: [Double]) -> Double {
    func lin(_ v: Double) -> Double { let x = v / 255; return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
    return 0.2126 * lin(c[0]) + 0.7152 * lin(c[1]) + 0.0722 * lin(c[2])
}

/// The web's contrastInk on a solid card: darker on white until 4.5:1; unchanged on the dark card.
private func readableInk(_ c: [Double], light: Bool) -> [Double] {
    guard light else { return c }
    var rgb = c
    let card = 1.05
    var k = 0
    while k < 40 && card / (luminance(rgb) + 0.05) < 4.5 {
        rgb = rgb.map { $0 * 0.95 }
        k += 1
    }
    return rgb.map { $0.rounded() }
}

// MARK: VPN

private struct VPNData: Sendable {
    var service = "gluetun"
    var name = ""
    var connected = false
    var failure: WidgetFailure?
    var color: String?
    var city = ""
    var country = ""
    var countryCode = ""
    var ip = ""
    var org = ""
    var hostname = ""
    var peersConnected: Int?
    var peersTotal: Int?
    var lat: Double?
    var lng: Double?
    var href = ""

    init(_ o: [String: JSONValue]) {
        service = o["service"]?.stringValue ?? "gluetun"
        name = o["name"]?.stringValue ?? ""
        connected = o["connected"]?.boolValue ?? false
        if o["error"] != nil && o["error"] != .null && o["error"] != .bool(false) && !connected {
            failure = WidgetFailure(kind: o["errorKind"]?.stringValue, code: o["errorCode"]?.stringValue)
        }
        color = o["color"]?.stringValue
        city = o["city"]?.stringValue ?? ""
        country = o["country"]?.stringValue ?? ""
        countryCode = (o["countryCode"]?.stringValue ?? "").uppercased()
        ip = o["ip"]?.stringValue ?? ""
        org = o["org"]?.stringValue ?? ""
        hostname = o["hostname"]?.stringValue ?? ""
        peersConnected = o["peersConnected"]?.doubleValue.map(Int.init)
        peersTotal = o["peersTotal"]?.doubleValue.map(Int.init)
        lat = o["lat"]?.doubleValue
        lng = o["lng"]?.doubleValue
        href = o["href"]?.stringValue ?? ""
    }

    init(failure: WidgetFailure) {
        self.failure = failure
    }

    static let demo = VPNData(["service": .string("gluetun"), "name": .string("Gluetun"), "connected": .bool(true),
                               "city": .string("Toronto"), "country": .string("Canada"), "countryCode": .string("CA"),
                               "ip": .string("203.0.113.24"), "org": .string("AS212238 Datacamp Limited"),
                               "lat": .number(43.7143), "lng": .number(-79.4065)])
}

private struct VPNView: View {
    let item: Item

    @Environment(\.serverClient) private var client
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL
    @AppStorage(PrefKey.demoWidgetData) private var demoWidgetData = false
    @State private var data: VPNData?
    @State private var hadData = false

    private var small: Bool { item.widgetSize == .small }
    private var light: Bool { colorScheme == .light }

    var body: some View {
        let design = HomeLayout.design(of: item.widgetSize)
        Group {
            if let data {
                content(data)
            } else {
                content(VPNData.demo, placeholder: true)
                    .redacted(reason: .placeholder)
            }
        }
        .frame(width: design.width, height: design.height)
        .onAppear { seed() }
        .task(id: "\(client?.baseURL.absoluteString ?? "")|\(demoWidgetData)") { await poll() }
        .announcesFailure(data?.failure, loaded: hadData, name: item.label.isEmpty ? WidgetText.t("connections", "widget.label") : item.label)
    }

    private var fg: Color { .primary }
    private var fg2: Color { .accessibleSecondary }
    private var fg3: Color { Color(.tertiaryLabel) }
    private var red: Color { light ? hex(0xD70015) : hex(0xFF4245) }

    private func content(_ d: VPNData, placeholder: Bool = false) -> some View {
        let isErr = d.failure != nil
        let on = d.connected
        let netbird = d.service == "netbird"
        let color = rgbOf(d.color) ?? rgbOf(on ? "#30D158" : "#8E8E93")!
        let stateText = ct(isErr ? "ui.unavailable" : on ? (netbird ? "ui.connected" : "ui.secured") : (netbird ? "ui.disconnected" : "ui.notSecured"))
        let stateInk = isErr ? red : on ? rgbColor(readableInk(color, light: light)) : fg2
        let dotInk = placeholder ? fg3 : isErr ? red : on ? rgbColor(color) : fg3
        let trimmed = d.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? (netbird ? ct("ui.mesh") : "VPN") : trimmed
        let place: String = {
            if isErr { return d.failure!.line }
            if netbird {
                if let c = d.peersConnected {
                    if let t = d.peersTotal, t != 0 { return ct("ui.peerRatio", ["count": t, "connected": WidgetText.number(c)]) }
                    return ct("ui.peerCount", ["count": c])
                }
                return d.hostname.isEmpty ? ct("ui.mesh") : d.hostname
            }
            if !d.city.isEmpty && !d.country.isEmpty { return "\(d.city), \(d.country)" }
            return !d.city.isEmpty ? d.city : !d.country.isEmpty ? d.country : on ? ct("ui.connected") : "\u{2014}"
        }()
        var metrics: [(String, String)] = []
        if !isErr {
            if netbird {
                if !d.hostname.isEmpty && d.hostname != place { metrics.append((ct("ui.hostLabel"), d.hostname)) }
            } else {
                if !d.ip.isEmpty { metrics.append((ct("ui.ipLabel"), d.ip)) }
                let org = d.org.replacing(/^AS\d+\s+/.ignoresCase(), with: "").trimmingCharacters(in: .whitespaces)
                if !org.isEmpty { metrics.append((ct("ui.providerLabel"), org)) }
            }
        }
        let cells = WorldMap.shared.cells(of: d.countryCode)
        let city: (Double, Double)? = on ? d.lat.flatMap { lat in d.lng.map { (lat, $0) } } : nil
        var said = [name, stateText]
        if isErr || (on && !place.isEmpty && place != "\u{2014}") { said.append(place) }
        if !d.ip.isEmpty { said.append("\(ct("ui.ipLabel")) \(d.ip)") }
        let spoken = placeholder ? String(localized: "Loading") : joinedList(said, plain: true)

        let state = HStack(spacing: 5) {
            Circle().fill(dotInk).frame(width: 7, height: 7)
            Text(stateText).foregroundStyle(stateInk)
        }
        .font(.system(size: 12, weight: .semibold))
        .lineLimit(1)
        .fixedSize()

        let geo = VPNGeo(cells: cells, color: color, connected: on && !placeholder, city: placeholder ? nil : city)

        return Group {
                if small {
                    VStack(spacing: 6) {
                        if !cells.isEmpty { geo.frame(width: 148, height: 74) }
                        VStack(spacing: 3) {
                            state
                            Text(place)
                                .font(.system(size: 15, weight: .bold))
                                .kerning(-0.3)
                                .foregroundStyle(fg)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .lineSpacing(15 * 1.18 - 17.9)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .padding(11)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 8) {
                                Text(isolated(name))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(fg)
                                    .lineLimit(1)
                                state
                            }
                            .padding(.bottom, 9)
                            Text(place)
                                .font(.system(size: 22, weight: .bold))
                                .kerning(-0.66)
                                .foregroundStyle(fg)
                                .lineLimit(2)
                                .lineSpacing(22 * 1.04 - 26.25)
                                .padding(.bottom, metrics.isEmpty ? 0 : 12)
                            if !metrics.isEmpty {
                                VStack(alignment: .leading, spacing: 6) {
                                    ForEach(Array(metrics.enumerated()), id: \.offset) { _, m in
                                        HStack(spacing: 9) {
                                            Text(m.0).font(.system(size: 13, weight: .medium)).foregroundStyle(fg2)
                                            Text(m.1).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                                                .kerning(-0.13).foregroundStyle(fg).truncationMode(.tail)
                                        }
                                        .lineLimit(1)
                                        .frame(height: 13 * 1.1)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        geo.frame(width: 150, height: 150)
                    }
                    .padding(16)
                }
            }
        .contentShape(.rect)
        .onTapGesture {
            if let url = URL(string: d.href), !d.href.isEmpty { openURL(url) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(d.href.isEmpty ? .isStaticText : .isLink)
    }

    private func seed() {
        guard data == nil, let raw = client?.cache.widget(LaunchCache.key(item.id, "vpn")), let value = try? JSONDecoder().decode(JSONValue.self, from: raw) else { return }
        if let o = value.objectValue {
            data = VPNData(o)
            hadData = true
        }
    }

    private func poll() async {
        guard let client else {
            data = .demo
            return
        }
        var everOk = false
        var fails = 0
        while !Task.isCancelled {
            do throws(ServerError) {
                let raw = try await client.widgetData(id: item.id, endpoint: "vpn")
                if let o = try? JSONDecoder().decode(JSONValue.self, from: raw).objectValue {
                    data = VPNData(o)
                    hadData = true
                    everOk = true
                    fails = 0
                }
            } catch {
                fails += 1
                if demoWidgetData {
                    data = .demo
                } else if !everOk || fails >= 2 {
                    data = VPNData(failure: WidgetFailure(error))
                }
            }
            try? await Task.sleep(for: .seconds(30))
        }
    }
}

/// The country as dots, each a little different in size and strength, with a
/// pin at the server's city.
private struct VPNGeo: View {
    let cells: [WorldMap.Cell]
    let color: [Double]
    let connected: Bool
    let city: (Double, Double)?

    var body: some View {
        Canvas { ctx, size in
            guard !cells.isEmpty else { return }
            let res = 3.0
            let W = size.width * res, H = size.height * res
            let minC = Double(cells.map(\.col).min()!), maxC = Double(cells.map(\.col).max()!)
            let minR = Double(cells.map(\.row).min()!), maxR = Double(cells.map(\.row).max()!)
            let gw = maxC - minC + 1, gh = maxR - minR + 1, pad = W * 0.05
            let cell = min((W - 2 * pad) / gw, (H - 2 * pad) / gh)
            let ox = (W - gw * cell) / 2 - minC * cell, oy = (H - gh * cell) / 2 - minR * cell
            let r = max(1.6, cell * 0.42)
            ctx.scaleBy(x: 1 / res, y: 1 / res)
            for d in cells {
                let x = ox + (Double(d.col) + 0.5) * cell, y = oy + (Double(d.row) + 0.5) * cell
                let a = Int32(truncatingIfNeeded: Int64(d.col) * 73856093)
                let b = Int32(truncatingIfNeeded: Int64(d.row) * 19349663)
                let seed = UInt32(bitPattern: a ^ b)
                let rv = r * (0.84 + Double((seed >> 16) & 255) / 255 * 0.34)
                let jitter = Double((seed >> 4) & 15) / 15
                let fill = connected ? rgbColor(color, 0.58 + jitter * 0.22) : Color(.sRGB, red: 150 / 255, green: 150 / 255, blue: 158 / 255, opacity: 0.5 + jitter * 0.2)
                ctx.fill(Path(ellipseIn: CGRect(x: x - rv, y: y - rv, width: rv * 2, height: rv * 2)), with: .color(fill))
            }
            if connected, let city {
                let g = WorldMap.shared.toGrid(lon: city.1, lat: city.0)
                let x = ox + (g.0 + 0.5) * cell, y = oy + (g.1 + 0.5) * cell
                let pin = Path(ellipseIn: CGRect(x: x - r * 1.5, y: y - r * 1.5, width: r * 3, height: r * 3))
                ctx.fill(pin, with: .color(.white))
                ctx.stroke(pin, with: .color(rgbColor(color, 0.9)), lineWidth: r * 0.5)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

// MARK: Map

private struct MapService: Sendable {
    let role: String
    let name: String
    let color: [Double]
    let adminURL: String
    let error: String
    let failure: WidgetFailure?
    let mark: Int
}

private struct LitCell: Sendable {
    let color: [Double]
    let over: Bool
    let role: String
    let cc: String
    let users: Double
    let service: String
    let mark: Int
}

/// Each service's dots take one of three shapes, so services differ by more than colour.
nonisolated private func markPath(_ mark: Int, _ x: Double, _ y: Double, _ r: Double) -> Path {
    switch mark % 3 {
    case 1:
        let side = r * 1.6
        return Path(roundedRect: CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side), cornerRadius: r * 0.2)
    case 2:
        let h = r * 1.15
        var p = Path()
        p.move(to: CGPoint(x: x, y: y - h))
        p.addLine(to: CGPoint(x: x + h, y: y))
        p.addLine(to: CGPoint(x: x, y: y + h))
        p.addLine(to: CGPoint(x: x - h, y: y))
        p.closeSubpath()
        return p
    default:
        return Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    }
}

private struct MarkShape: Shape {
    let mark: Int
    func path(in rect: CGRect) -> Path {
        markPath(mark, rect.midX, rect.midY, min(rect.width, rect.height) / 2 / (mark % 3 == 2 ? 1.15 : 1))
    }
}

private struct MapPoint: Sendable {
    let cell: WorldMap.Cell
    let color: [Double]
    let role: String
    let service: String
    let city: String
    let country: String
}

private struct MapLayers: Sendable {
    var lit: [String: LitCell] = [:]
    var points: [MapPoint] = []
    var legend: [MapService] = []
    var spoken = ""
    var showLegend = true
    var href = ""
    var empty = false

    init(_ o: [String: JSONValue]) {
        let meta = o["meta"]?.objectValue ?? [:]
        showLegend = meta["showLegend"]?.boolValue != false
        href = meta["href"]?.stringValue ?? ""
        let list = (o["services"]?.arrayValue ?? []).compactMap(\.objectValue)
        empty = list.isEmpty
        let fallback = rgbOf("#DB34F2")!
        let lang = Locale(identifier: AppLanguage.code)
        struct S { let o: [String: JSONValue]; let role: String; let name: String }
        let services = list.enumerated().map { idx, s in
            S(o: s, role: s["id"]?.stringValue ?? "\(s["type"]?.stringValue ?? "")-\(idx)",
              name: s["name"]?.stringValue ?? s["type"]?.stringValue ?? ct("ui.service"))
        }.sorted { $0.name.compare($1.name, options: [.caseInsensitive, .numeric, .diacriticInsensitive], locale: lang) == .orderedAscending }
        var taken = Set<String>()
        var said: [String: String] = [:]
        var marks: [String: Int] = [:]
        let M = WorldMap.shared
        for (index, s) in services.enumerated() {
            let color = rgbOf(s.o["color"]?.stringValue) ?? fallback
            let error = s.o["error"]?.stringValue ?? ""
            let failure = error.isEmpty ? nil : WidgetFailure(kind: s.o["errorKind"]?.stringValue ?? "internal", code: s.o["errorCode"]?.stringValue)
            marks[s.role] = index % 3
            legend.append(MapService(role: s.role, name: s.name, color: color, adminURL: s.o["adminUrl"]?.stringValue ?? "", error: error, failure: failure, mark: index % 3))
            if let failure {
                said[s.role] = "\(failure.line). \(error.hasSuffix(".") ? String(error.dropLast()) : error)"
                continue
            }
            if s.o["kind"]?.stringValue == "point", let lat = s.o["lat"]?.doubleValue, let lng = s.o["lng"]?.doubleValue,
               let cell = M.pointCell(lat: lat, lng: lng) {
                taken.insert(cell.key)
                let city = s.o["city"]?.stringValue ?? "", country = s.o["country"]?.stringValue ?? ""
                points.append(MapPoint(cell: cell, color: color, role: s.role, service: s.name, city: city, country: country))
                said[s.role] = joinedList([city, country].filter { !$0.isEmpty }, plain: true)
            }
        }
        for s in services where s.o["error"]?.stringValue?.isEmpty ?? true {
            guard s.o["kind"]?.stringValue == "regions", let regions = s.o["regions"]?.objectValue else { continue }
            let color = rgbOf(s.o["color"]?.stringValue) ?? fallback
            let shares = M.allocate(regions.compactMapValues { $0.doubleValue })
            for a in shares {
                for cell in M.place(a.cc, a.n, taken: &taken) {
                    lit[cell.key] = LitCell(color: color, over: a.over, role: s.role, cc: a.cc, users: a.users, service: s.name, mark: marks[s.role] ?? 0)
                }
            }
            let top = shares.sorted { $0.users > $1.users }
            var words = top.prefix(10).map { "\(regionName($0.cc)) \(WidgetText.number($0.users))" }
            if top.count > 10 { words.append(ct("ui.more", ["n": top.count - 10])) }
            said[s.role] = joinedList(words, plain: true)
        }
        spoken = legend.map { l in said[l.role].flatMap { $0.isEmpty ? nil : "\(l.name): \($0)" } ?? l.name }.joined(separator: ". ")
    }
}

private struct ConnectionsMapView: View {
    let item: Item

    @Environment(\.serverClient) private var client
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL
    @Environment(\.layoutDirection) private var direction
    @State private var layers: MapLayers?
    @State private var failure: WidgetFailure?
    @State private var emphasis: String?
    @State private var tip: (info: TipInfo, at: CGPoint)?
    @State private var popover: String?
    @State private var tipSize: CGSize = .zero
    @State private var settle: Task<Void, Never>?

    private struct TipInfo { let service: String; let color: [Double]; let cc: String?; let users: Double; let place: String }

    private var light: Bool { colorScheme == .light }

    /// The web's layout at 3x: pitch 3.4, top 13.6, the 100 columns centred.
    private static let res = 3.0
    private static let p = max(2, (3.4 * res).rounded())
    private static let x0 = ((360 * res - 100 * p) / 2).rounded()
    private static let y0 = (13.6 * res).rounded()
    private static let off = (p / 3).rounded()
    private static func cx(_ c: Int) -> Double { (x0 + Double(c) * p + off) / res }
    private static func cy(_ r: Int) -> Double { (y0 + Double(r) * p + off) / res }
    private static var pt: Double { p / res }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            map
                .staleData(failure != nil && layers != nil)
            if let layers, layers.showLegend, !layers.legend.isEmpty, failure == nil {
                legend(layers)
                    .padding(.leading, 13.4)
                    .padding(.bottom, 15.9)
            }
            if let failure {
                WidgetFailureCaption(failure: failure)
                    .environment(\.layoutDirection, direction)
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if layers?.empty == true {
                WidgetFailureCaption(glyph: nil, line: ct("ui.noData"), center: true)
                    .environment(\.layoutDirection, direction)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let tip { tipView(tip.info, at: tip.at) }
        }
        .frame(width: 360, height: 170)
        .environment(\.layoutDirection, .leftToRight)
        .onAppear { seed() }
        .task(id: client?.baseURL) { await poll() }
        .announcesFailure(failure, loaded: layers != nil, name: item.label.isEmpty ? WidgetText.t("connections", "widget.label") : item.label)
    }

    /// A tap on a legend item picks out its service on the map for 3 seconds; a second tap ends it.
    private func emphasize(_ role: String) {
        settle?.cancel()
        if emphasis == role {
            emphasis = nil
            return
        }
        emphasis = role
        settle = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { emphasis = nil }
        }
    }

    private func shown(_ role: String) -> Bool { emphasis == nil || emphasis == role }

    private var map: some View {
        let lit = layers?.lit ?? [:]
        let points = layers?.points ?? []
        let p = Self.pt
        let grey = light ? hex(0x3C3C43, 0.26) : hex(0xE4E4EC, 0.26)
        let background = light ? Color.white : hex(0x1C1C1E)
        return Canvas { ctx, _ in
            func disc(_ x: Double, _ y: Double, _ r: Double, _ c: Color) {
                ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(c))
            }
            for d in WorldMap.shared.all {
                if let v = lit[d.key], shown(v.role) { continue }
                disc(Self.cx(d.col), Self.cy(d.row), p / 3, grey)
            }
            for (k, v) in lit where shown(v.role) {
                let c = k.split(separator: ",").compactMap { Int($0) }
                ctx.fill(markPath(v.mark, Self.cx(c[0]), Self.cy(c[1]), v.over ? p * 0.75 : p / 2), with: .color(rgbColor(v.color)))
            }
            for pt in points where shown(pt.role) { disc(Self.cx(pt.cell.col), Self.cy(pt.cell.row), p, background) }
            for pt in points where shown(pt.role) { disc(Self.cx(pt.cell.col), Self.cy(pt.cell.row), p * 2 / 3, rgbColor(pt.color)) }
        }
        .contentShape(.rect)
        .onTapGesture(coordinateSpace: .local) { location in
            if let info = hit(location) {
                tip = (info, location)
            } else if tip != nil {
                tip = nil
            } else if let href = layers?.href, !href.isEmpty, let url = URL(string: href) {
                openURL(url)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(ct("ui.worldMap"))
        .accessibilityValue(layers?.spoken ?? (failure?.line ?? String(localized: "Loading")))
        .accessibilityAddTraits((layers?.href.isEmpty ?? true) ? .isImage : [.isImage, .isLink])
        .accessibilityAction {
            if let href = layers?.href, let url = URL(string: href), !href.isEmpty { openURL(url) }
        }
    }

    private func hit(_ at: CGPoint) -> TipInfo? {
        guard let layers else { return nil }
        let thr = 12.0
        var best: TipInfo?
        var bd = thr * thr
        func test(_ col: Int, _ row: Int, _ info: TipInfo) {
            let dx = Self.cx(col) - at.x, dy = Self.cy(row) - at.y, d = dx * dx + dy * dy
            if d < bd { bd = d; best = info }
        }
        for (k, v) in layers.lit {
            let c = k.split(separator: ",").compactMap { Int($0) }
            test(c[0], c[1], TipInfo(service: v.service, color: v.color, cc: v.cc, users: v.users, place: ""))
        }
        for pt in layers.points {
            test(pt.cell.col, pt.cell.row, TipInfo(service: pt.service, color: pt.color, cc: nil, users: 0,
                                                   place: (pt.city.isEmpty ? "" : pt.city + ", ") + pt.country))
        }
        return best
    }

    private func tipView(_ info: TipInfo, at: CGPoint) -> some View {
        let body = VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Circle().fill(rgbColor(info.color)).frame(width: 7, height: 7).shadow(color: rgbColor(info.color), radius: 2.5)
                Text(info.service)
            }
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(hex(0xEBEBF5, 0.82))
            .padding(.bottom, 5)
            if let cc = info.cc {
                HStack(spacing: 12) {
                    Text(regionName(cc))
                        .font(.system(size: 14, weight: .bold)).kerning(-0.14).foregroundStyle(.white)
                    Spacer(minLength: 0)
                    HStack(spacing: 4) {
                        Circle().fill(Color(.systemGreen)).frame(width: 6, height: 6)
                        Text(ct("ui.online"))
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(.systemGreen))
                }
                .padding(.bottom, 4)
                HStack(spacing: 16) {
                    Text(ct("ui.users")).foregroundStyle(Color.accessibleSecondary)
                    Spacer(minLength: 0)
                    Text(WidgetText.number(info.users)).fontWeight(.semibold).monospacedDigit().foregroundStyle(.white)
                }
                .font(.system(size: 12, weight: .medium))
            } else {
                Text(info.place).font(.system(size: 14, weight: .semibold)).kerning(-0.14).foregroundStyle(.white)
            }
        }
        .lineLimit(1)
        .padding(.vertical, 9)
        .padding(.horizontal, 11)
        .frame(minWidth: 118, maxWidth: 210, alignment: .leading)
        .fixedSize()
        .environment(\.layoutDirection, direction)
        .environment(\.colorScheme, .dark)
        .background {
            RoundedRectangle(cornerRadius: 13)
                .fill(.ultraThinMaterial)
                .environment(\.colorScheme, .dark)
                .overlay(RoundedRectangle(cornerRadius: 13).fill(Color(.sRGB, red: 30 / 255, green: 30 / 255, blue: 34 / 255, opacity: 0.84)))
                .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.1), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.5), radius: 13, y: 8)
        }
        var x = at.x + 13, y = at.y + 13
        if x + tipSize.width > 360 - 8 { x = at.x - tipSize.width - 13 }
        if y + tipSize.height > 170 - 8 { y = at.y - tipSize.height - 13 }
        return body
            .onGeometryChange(for: CGSize.self) { $0.size } action: { tipSize = $0 }
            .offset(x: max(8, x), y: max(8, y))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    // Legend

    private var keyInk: Color { light ? hex(0x3C3C43, 0.72) : hex(0xEBEBF5, 0.6) }

    private func legend(_ layers: MapLayers) -> some View {
        let all = layers.legend
        let shown = all.count > 3 ? Array(all.prefix(2)) : all
        let rest = all.count > 3 ? Array(all.dropFirst(2)) : []
        let outline = light ? Color.white : hex(0x1C1C1E)
        return VStack(alignment: .leading, spacing: 3.4) {
            ForEach(shown, id: \.role) { l in legendItem(l) }
            if !rest.isEmpty {
                let count = ct("ui.more", ["n": rest.count])
                Button { popover = "more" } label: {
                    HStack(spacing: 6.8) {
                        if rest.contains(where: { $0.failure != nil }) {
                            Circle().strokeBorder(keyInk, lineWidth: 1.5).frame(width: 9, height: 9)
                        }
                        Text(isolated(count))
                    }
                    .padding(.leading, rest.contains(where: { $0.failure != nil }) ? 0 : 15.9)
                    .contentShape(.rect.inset(by: -4))
                }
                .buttonStyle(.plain)
                .popover(isPresented: Binding { popover == "more" } set: { if !$0 { popover = nil } }) {
                    popRows(rest)
                }
                .accessibilityLabel(joinedList([count] + rest.map { l in l.failure.map { "\(l.name) \($0.line)" } ?? l.name }, plain: true))
            }
        }
        .font(.system(size: 13.6, weight: .semibold))
        .foregroundStyle(keyInk)
        .shadow(color: outline, radius: 0, x: 1, y: 0)
        .shadow(color: outline, radius: 0, x: -1, y: 0)
        .shadow(color: outline, radius: 0, x: 0, y: 1)
        .shadow(color: outline, radius: 0, x: 0, y: -1)
    }

    private func dot(_ l: MapService, size: CGFloat = 9) -> some View {
        ZStack {
            if l.failure != nil {
                MarkShape(mark: l.mark).stroke(rgbColor(l.color), lineWidth: 1.5).padding(0.75)
            } else {
                MarkShape(mark: l.mark).fill(rgbColor(l.color))
            }
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder private func legendItem(_ l: MapService) -> some View {
        let label = HStack(alignment: l.failure != nil ? .top : .center, spacing: 6.8) {
            dot(l).padding(.top, l.failure != nil ? 4 : 0)
            VStack(alignment: .leading, spacing: 0) {
                Text(isolated(l.name)).lineLimit(1).frame(maxWidth: 66, alignment: .leading).frame(height: 17)
                if let f = l.failure {
                    HStack(spacing: 4) {
                        Image(f.glyph).resizable().frame(width: 10, height: 10)
                        Text(isolated(f.line)).lineLimit(1)
                    }
                    .font(.system(size: 11, weight: .medium))
                    .frame(maxWidth: 132, alignment: .leading)
                    .frame(height: 13.5)
                }
            }
        }
        .opacity(emphasis == nil || emphasis == l.role ? 1 : 0.45)
        .animation(.linear(duration: 0.12), value: emphasis)
        if l.failure != nil {
            Button { popover = l.role } label: { label.contentShape(.rect.inset(by: -4)) }
                .buttonStyle(EmphasisPress(role: l.role, emphasis: $emphasis))
                .popover(isPresented: Binding { popover == l.role } set: { if !$0 { popover = nil } }) { popRows([l]) }
                .accessibilityLabel(joinedList([l.name, l.failure!.line], plain: true))
                .accessibilityHint(l.error)
        } else if !l.adminURL.isEmpty, let url = URL(string: l.adminURL) {
            Button { openURL(url) } label: { label.contentShape(.rect.inset(by: -4)) }
                .buttonStyle(EmphasisPress(role: l.role, emphasis: $emphasis))
                .accessibilityLabel(ct("ui.openService", ["service": l.name]))
        } else {
            label
                .contentShape(.rect.inset(by: -4))
                .onTapGesture { emphasize(l.role) }
        }
    }

    private func popRows(_ rows: [MapService]) -> some View {
        let sub = Color.accessibleSecondary
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, l in
                    if i > 0 { Divider().padding(.vertical, 8) }
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 6) {
                            dot(l, size: 7)
                            Text(isolated(l.name))
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(sub)
                        if let f = l.failure {
                            Text(f.line).font(.system(size: 13.6, weight: .semibold)).kerning(-0.14).padding(.top, 3)
                            Text(l.error).font(.system(size: 12, weight: .medium)).foregroundStyle(sub).padding(.top, 2)
                                .multilineTextAlignment(direction == .rightToLeft ? .trailing : .leading)
                                .environment(\.layoutDirection, .leftToRight)
                            if !l.adminURL.isEmpty, let url = URL(string: l.adminURL) {
                                Button(ct("ui.openService", ["service": l.name])) { popover = nil; openURL(url) }
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.tint)
                                    .padding(.top, 6)
                            }
                        }
                    }
                }
            }
            .padding(EdgeInsets(top: 9, leading: 11, bottom: 10, trailing: 12))
            .frame(maxWidth: 236, alignment: .leading)
            .fixedSize(horizontal: true, vertical: false)
        }
        .scrollBounceBehavior(.basedOnSize)
        .environment(\.layoutDirection, direction)
        .presentationCompactAdaptation(.popover)
        .presentationBackground(light ? Color.white : hex(0x2C2C2E))
    }

    private func seed() {
        guard layers == nil, let raw = client?.cache.widget(LaunchCache.key(item.id, "map")), let value = try? JSONDecoder().decode(JSONValue.self, from: raw) else { return }
        if let o = value.objectValue { layers = MapLayers(o) }
    }

    private func poll() async {
        guard let client else {
            layers = MapLayers(["services": .array([])])
            return
        }
        var everOk = false
        var fails = 0
        while !Task.isCancelled {
            do throws(ServerError) {
                let raw = try await client.widgetData(id: item.id, endpoint: "map")
                if let o = try? JSONDecoder().decode(JSONValue.self, from: raw).objectValue {
                    layers = MapLayers(o)
                    failure = nil
                    everOk = true
                    fails = 0
                }
            } catch {
                fails += 1
                if !everOk || fails >= 2 { failure = WidgetFailure(error) }
            }
            try? await Task.sleep(for: .seconds(60))
        }
    }
}

/// Highlights the item's service on the map while it is pressed.
private struct EmphasisPress: ButtonStyle {
    let role: String
    @Binding var emphasis: String?
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, pressed in emphasis = pressed ? role : nil }
    }
}
