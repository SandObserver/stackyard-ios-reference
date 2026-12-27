import SwiftUI

/// The web weather widget's condition groups, from mapCode in widget.js.
nonisolated enum WeatherCondition: String, Sendable {
    case clear, few, scattered, broken, shower, rain, thunder, snow, mist, drizzle
    case fdrizzle, frain, sleet, rainsnow, grains, hail, thinmist, rime, haze, smoke
    case dust, ash, squall, tornado

    /// Drawn at 87 % around the art's lower middle, as the web's `.ico.fit`.
    var fits: Bool {
        switch self {
        case .few, .shower, .rain, .thunder, .snow, .drizzle, .fdrizzle, .frain, .sleet,
             .rainsnow, .grains, .hail, .tornado: true
        default: false
        }
    }

    static func of(code: Int, condition: String?) -> (WeatherCondition, String) {
        switch code {
        case 0: return (.clear, WidgetText.t("weather", "ui.clear"))
        case 1: return (.few, WidgetText.t("weather", "ui.mostlyClear"))
        case 2: return (.scattered, WidgetText.t("weather", "ui.partlyCloudy"))
        case 3: return (.broken, WidgetText.t("weather", "ui.cloudy"))
        case 4: return condition == "ash" ? (.ash, WidgetText.t("weather", "ui.volcanicAsh")) : (.smoke, WidgetText.t("weather", "ui.smoke"))
        case 5: return (.haze, WidgetText.t("weather", "ui.haze"))
        default: break
        }
        if condition == "sand" { return (.dust, WidgetText.t("weather", "ui.sand")) }
        switch code {
        case 6...9, 30...35: return (.dust, WidgetText.t("weather", "ui.dust"))
        case 10: return (.thinmist, WidgetText.t("weather", "ui.mist"))
        case 18: return (.squall, WidgetText.t("weather", "ui.squalls"))
        case 19: return (.tornado, WidgetText.t("weather", "ui.tornado"))
        case 45: return (.mist, WidgetText.t("weather", "ui.fog"))
        case 48: return (.rime, WidgetText.t("weather", "ui.rimeFog"))
        case 56, 57: return (.fdrizzle, WidgetText.t("weather", "ui.freezingDrizzle"))
        case 51...55: return (.drizzle, WidgetText.t("weather", "ui.drizzle"))
        case 66, 67: return (.frain, WidgetText.t("weather", "ui.freezingRain"))
        case 68, 69: return (.rainsnow, WidgetText.t("weather", "ui.rainAndSnow"))
        case 61...65: return (.rain, WidgetText.t("weather", "ui.rain"))
        case 77: return (.grains, WidgetText.t("weather", "ui.snowGrains"))
        case 79: return (.sleet, WidgetText.t("weather", "ui.sleet"))
        case 80...82: return (.shower, WidgetText.t("weather", "ui.showers"))
        case 71...76: return (.snow, WidgetText.t("weather", "ui.snow"))
        case 85, 86: return (.snow, WidgetText.t("weather", "ui.snowShowers"))
        case 96, 99: return (.hail, WidgetText.t("weather", "ui.hailstorm"))
        case 95...: return (.thunder, WidgetText.t("weather", "ui.thunderstorm"))
        default: return (.broken, WidgetText.t("weather", "ui.cloudy"))
        }
    }
}

func weatherHex(_ hex: UInt32, _ opacity: Double = 1) -> Color {
    Color(
        .sRGB,
        red: Double((hex >> 16) & 0xFF) / 255,
        green: Double((hex >> 8) & 0xFF) / 255,
        blue: Double(hex & 0xFF) / 255,
        opacity: opacity
    )
}

/// One weather drawing on the web's 100 × 100 grid, with its motion. A port
/// of buildIcon in the web widget, layer for layer and in the same order.
struct WeatherScene {
    let condition: WeatherCondition
    let day: Bool
    private(set) var layers: [Layer] = []
    private var random: SeededRandom

    enum Layer {
        case still((inout GraphicsContext, CGAffineTransform) -> Void)
        case fall(Faller)
        case bolt
        case flash
        case gust(GustFlow)
        case spin(Spinner)
    }

    var animates: Bool {
        layers.contains { if case .still = $0 { false } else { true } }
    }

    init(_ condition: WeatherCondition, day: Bool) {
        self.condition = condition
        self.day = day
        random = SeededRandom(seed: Self.stableSeed(condition.rawValue) &+ (day ? 1 : 2))
        build()
    }

    private static func stableSeed(_ text: String) -> UInt64 {
        text.utf8.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1)) &* 1099511628211 }
    }

    // MARK: Constants from widget.js

    private static let pc = (x: 8.0, y: -3.0, w: 84.0)
    private static let base = -3.0 + 0.702 * 84.0
    private static let sky = (cx: 78.0, cy: 27.0, r: 31.0)
    private static let lane = (30.0, 64.0)
    private static let wide = (20.0, 80.0)
    private static let flakeY = base + 3
    private static let still: [Faller.Motion: Double] = [.drop: -6, .flake: 1, .pellet: -1.5]
    private static let drizzleStill = -4.5
    private static let bands: [(Double, Double, Double, Double)] = [
        (10, 14, 80, 0.5), (0, 28, 96, 0.75), (14, 42, 84, 0.9), (2, 56, 90, 0.65), (18, 68, 66, 0.4),
    ]

    private var grey: UInt32 { day ? 0x8E8E93 : 0xFFFFFF }

    // MARK: buildIcon

    private mutating func build() {
        let pc = Self.pc
        switch condition {
        case .clear: orb(50, 50, 42)
        case .few: over(orbAt: (77, 35, 37), x: 2, y: 18, w: 96)
        case .scattered: cloud(2, 14, 96)
        case .broken:
            cloud(36, 6, 78, back: true)
            cloud(0, 20, 88)
        case .shower:
            rainFall()
            cloud(pc.x, pc.y, pc.w)
        case .rain:
            rainFall()
            over(orbAt: Self.sky, x: pc.x, y: pc.y, w: pc.w)
        case .thunder: storm()
        case .snow:
            snowFall()
            over(orbAt: Self.sky, x: pc.x, y: pc.y, w: pc.w)
        case .mist: haze([grey], day ? 0.6 : 0.7)
        case .drizzle:
            drizzle(6, Spread(shift: 0.25))
            cloud(pc.x, pc.y, pc.w)
        case .fdrizzle:
            drizzle(4, mix(Self.wide, 6, [0, 2, 3, 5], still: Self.drizzleStill))
            flakes(2, 3.2, 2, 0x3CD3FE, mix(Self.wide, 6, [1, 4], .flake))
            cloud(pc.x, pc.y, pc.w)
        case .frain:
            drops(3, mix(Self.wide, 5, [0, 2, 4], .drop))
            flakes(2, 4, 2.2, 0x3CD3FE, mix(Self.wide, 5, [1, 3], .flake))
            cloud(pc.x, pc.y, pc.w)
        case .sleet:
            drops(3, mix(Self.wide, 6, [0, 2, 4], .drop))
            pellets(3, 2.3, (1.3, 1.7), mix(Self.wide, 6, [1, 3, 5], .pellet))
            cloud(pc.x, pc.y, pc.w)
        case .rainsnow:
            drops(3, mix(Self.wide, 5, [0, 2, 4], .drop))
            flakes(2, 4.6, 2.6, day ? 0x00D2E0 : 0xFFFFFF, mix(Self.wide, 5, [1, 3], .flake))
            cloud(pc.x, pc.y, pc.w)
        case .grains:
            pellets(5, 1.8, (1.6, 2.2), Spread(shift: 0.75))
            cloud(pc.x, pc.y, pc.w)
        case .hail:
            pellets(4, 2.6, (1.1, 1.4), mix(Self.wide, 6, [0, 1, 4, 5], .pellet))
            storm()
        case .thinmist:
            haze([grey], day ? 0.5 : 0.6, bands: [(6, 30, 88, 0.55), (16, 46, 78, 0.75), (4, 62, 84, 0.5)])
        case .rime: haze([grey, 0x3CD3FE], day ? 0.6 : 0.7)
        case .haze:
            orb(50, 34, 24)
            haze([day ? 0xFF9230 : 0x8E8E93], day ? 0.55 : 0.7, bands: [(2, 32, 96, 0.45), (12, 46, 84, 0.7), (0, 60, 92, 0.55)])
        case .smoke: haze([day ? 0x636366 : 0x8E8E93], day ? 0.75 : 0.85)
        case .dust:
            orb(50, 34, 24, dim: day ? 0.55 : 0.45)
            haze([0xB78A66], 0.8, bands: [(2, 30, 96, 0.55), (12, 44, 84, 0.85), (0, 58, 92, 0.7), (18, 70, 64, 0.45), (10, 16, 80, 0.35)])
        case .ash:
            orb(50, 34, 24, dim: day ? 0.4 : 0.35)
            haze([day ? 0x48484A : 0x8E8E93], day ? 0.8 : 0.85)
        case .squall:
            gust(6, 20, 84, 0, 8)
            gust(18, 38, 74, 1, 8)
            gust(2, 56, 62, 2, 7)
        case .tornado: tornado()
        }
    }

    // MARK: Shapes

    static func circle(_ cx: Double, _ cy: Double, _ r: Double) -> Path {
        Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
    }

    static func cloudPath(_ x: Double, _ y: Double, _ w: Double) -> Path {
        let rs = 0.226 * w
        let rb = 0.351 * w
        let base = y + 0.702 * w
        let sx = x + rs
        let sy = base - rs
        let bx = x + w - rb
        let by = base - rb
        return circle(sx, sy, rs)
            .union(circle(bx, by, rb))
            .union(Path(CGRect(x: sx, y: sy, width: bx - sx, height: base - sy)))
    }

    /// Points along a circle, clockwise on screen from `from` to `to` degrees.
    private static func arc(_ path: inout Path, _ cx: Double, _ cy: Double, _ r: Double, from: Double, to: Double) {
        let steps = 24
        for i in 0...steps {
            let a = (from + (to - from) * Double(i) / Double(steps)) * .pi / 180
            path.addLine(to: CGPoint(x: cx + r * cos(a), y: cy + r * sin(a)))
        }
    }

    private static let maria: [(Double, Double, Double)] = [
        (-0.32, -0.28, 0.26), (-0.08, -0.44, 0.16), (-0.46, 0.06, 0.18),
        (0.3, -0.02, 0.2), (0.4, 0.22, 0.13), (-0.04, 0.42, 0.14),
    ]
    private static let pits: [(Double, Double, Double)] = [(0.5, -0.36, 0.06), (0.12, 0.08, 0.05), (0.2, 0.56, 0.06)]

    static func drawOrb(_ context: inout GraphicsContext, _ t: CGAffineTransform, day: Bool, _ cx: Double, _ cy: Double, _ r: Double, dim: Double = 1) {
        let k = t.a
        context.drawLayer { layer in
            layer.opacity = dim
            if day {
                layer.fill(circle(cx, cy, r).applying(t), with: .color(weatherHex(0xFF9230)))
                layer.stroke(circle(cx, cy, r * 0.95).applying(t), with: .color(weatherHex(0xFFD600, 0.55)), lineWidth: r * 0.1 * k)
            } else {
                layer.fill(circle(cx, cy, r).applying(t), with: .color(.white.opacity(0.92)))
                layer.drawLayer { soft in
                    soft.opacity = 0.22
                    soft.addFilter(.blur(radius: k))
                    for (x, y, s) in maria {
                        soft.fill(circle(cx + x * r, cy + y * r, s * r).applying(t), with: .color(weatherHex(0x8E8E93)))
                    }
                }
                for (x, y, s) in pits {
                    layer.fill(circle(cx + x * r, cy + y * r, s * r).applying(t), with: .color(weatherHex(0x8E8E93, 0.35)))
                }
            }
        }
    }

    /// The web's glass(): tinted fills clipped to the shape, a glow inside, and a white rim.
    static func drawGlass(
        _ context: inout GraphicsContext, _ t: CGAffineTransform, day: Bool, _ shape: Path,
        layers: [(UInt32, Double)]? = nil, rim: Double = 1.8,
        glow: ((inout GraphicsContext) -> Void)? = nil
    ) {
        let path = shape.applying(t)
        let fills = (layers ?? (day ? [(0x8E8E93, 0.4)] : [(0xFFFFFF, 0.6)])) + [(0x0091FF, 0.06)]
        context.drawLayer { glass in
            glass.clip(to: path)
            if let glow {
                glass.drawLayer { g in
                    g.addFilter(.blur(radius: 5 * t.a))
                    glow(&g)
                }
            }
            for (hex, opacity) in fills {
                glass.fill(path, with: .color(weatherHex(hex, opacity)))
            }
        }
        context.stroke(path, with: .color(.white.opacity(day ? 0.45 : 0.22)), lineWidth: rim * t.a)
    }

    private mutating func orb(_ cx: Double, _ cy: Double, _ r: Double, dim: Double = 1) {
        let day = day
        layers.append(.still { c, t in Self.drawOrb(&c, t, day: day, cx, cy, r, dim: dim) })
    }

    private mutating func cloud(_ x: Double, _ y: Double, _ w: Double, back: Bool = false) {
        let day = day
        let fills: [(UInt32, Double)]? = back ? (day ? [(0xFFFFFF, 0.6), (0x8E8E93, 0.16)] : [(0xFFFFFF, 0.85)]) : nil
        layers.append(.still { c, t in Self.drawGlass(&c, t, day: day, Self.cloudPath(x, y, w), layers: fills) })
    }

    private mutating func over(orbAt o: (Double, Double, Double), x: Double, y: Double, w: Double) {
        let day = day
        layers.append(.still { c, t in
            Self.drawOrb(&c, t, day: day, o.0, o.1, o.2)
            Self.drawGlass(
                &c, t, day: day, Self.cloudPath(x, y, w),
                layers: day ? [(0xFFFFFF, 0.5), (0x8E8E93, 0.15)] : [(0x8E8E93, 0.35)],
                glow: { g in Self.drawOrb(&g, t, day: day, o.0, o.1, o.2) }
            )
        })
    }

    // MARK: Falling parts

    struct Spread {
        var lane = WeatherScene.lane
        var slots: Int?
        var at: [Int]?
        var shift = 0.5
        var opacity = 1.0
    }

    private func mix(_ lane: (Double, Double), _ slots: Int, _ at: [Int], _ part: Faller.Motion) -> Spread {
        mix(lane, slots, at, still: Self.still[part] ?? 0)
    }

    private func mix(_ lane: (Double, Double), _ slots: Int, _ at: [Int], still: Double) -> Spread {
        Spread(lane: lane, slots: slots, at: at, shift: 0.5 - still * Double(slots) / (lane.1 - lane.0))
    }

    private mutating func falling(_ n: Int, _ shape: Faller.Shape, _ motion: Faller.Motion, _ duration: (Double, Double), _ spread: Spread) {
        let slots = Double(spread.slots ?? n)
        let step = (spread.lane.1 - spread.lane.0) / slots
        for i in 0..<n {
            let d = random.next(in: duration.0...duration.1)
            let delay = random.next(in: 0...d)
            let slot = Double(spread.at?[i] ?? i)
            layers.append(.fall(Faller(
                shape: shape, motion: motion,
                x: spread.lane.0 + (slot + spread.shift) * step,
                lane: spread.lane, duration: d, delay: delay, opacity: spread.opacity,
                seed: random.nextSeed()
            )))
        }
    }

    private mutating func rainFall() {
        falling(2, .drop(k: 0.7, width: 2.2), .drop, (1.6, 2), Spread(opacity: 0.5))
        falling(4, .drop(k: 1, width: 3.6), .drop, (0.95, 1.25), Spread())
    }

    private mutating func drops(_ n: Int, _ s: Spread) { falling(n, .drop(k: 1, width: 3.6), .drop, (0.95, 1.25), s) }
    private mutating func drizzle(_ n: Int, _ s: Spread) { falling(n, .drop(k: 0.38, width: 3.2), .drop, (1.5, 2), s) }

    private mutating func pellets(_ n: Int, _ r: Double, _ d: (Double, Double), _ s: Spread) {
        falling(n, .pellet(r: r, color: day ? 0x3CD3FE : 0xFFFFFF), .pellet, d, s)
    }

    private mutating func flakes(_ n: Int, _ r: Double, _ w: Double, _ color: UInt32, _ s: Spread) {
        falling(n, .flake(r: r, width: w, color: color), .flake, (3.6, 4.8), s)
    }

    private mutating func snowFall() {
        let c: UInt32 = day ? 0x00D2E0 : 0xFFFFFF
        falling(2, .flake(r: 2.8, width: 1.8, color: c), .flake, (5.5, 7.5), Spread(opacity: 0.55))
        flakes(3, 4.6, 2.6, c, Spread(shift: 0.75))
    }

    // MARK: Storm, haze, gusts, tornado

    private mutating func storm() {
        layers.append(.bolt)
        cloud(Self.pc.x, Self.pc.y, Self.pc.w)
        layers.append(.flash)
    }

    private mutating func haze(_ colours: [UInt32], _ opacity: Double, bands: [(Double, Double, Double, Double)] = WeatherScene.bands) {
        layers.append(.still { c, t in
            c.drawLayer { layer in
                layer.opacity = opacity
                layer.addFilter(.blur(radius: 1.6 * t.a))
                for (i, (x, y, w, o)) in bands.enumerated() {
                    let colour = colours[i % colours.count]
                    let rect = CGRect(x: x, y: y, width: w, height: 9)
                    let shape = Path(roundedRect: rect, cornerRadius: 4.5).applying(t)
                    let gradient = Gradient(stops: [
                        .init(color: weatherHex(colour, 0), location: 0),
                        .init(color: weatherHex(colour, o), location: 0.3),
                        .init(color: weatherHex(colour, o), location: 0.7),
                        .init(color: weatherHex(colour, 0), location: 1),
                    ])
                    layer.fill(shape, with: .linearGradient(
                        gradient,
                        startPoint: CGPoint(x: rect.minX, y: rect.midY).applying(t),
                        endPoint: CGPoint(x: rect.maxX, y: rect.midY).applying(t)
                    ))
                }
            }
        })
    }

    private mutating func gust(_ x: Double, _ y: Double, _ w: Double, _ i: Int, _ h: Double) {
        let day = day
        let r = h / 2
        var shape = Path()
        shape.move(to: CGPoint(x: x + w - r, y: y - r))
        Self.arc(&shape, x + w - r, y, r, from: -90, to: 90)
        shape.addLine(to: CGPoint(x: x, y: y + 0.5))
        Self.arc(&shape, x, y, 0.5, from: 90, to: 270)
        shape.closeSubpath()
        layers.append(.still { c, t in Self.drawGlass(&c, t, day: day, shape, rim: 1) })
        let len = w - r - 4
        let seg = len * 0.24
        layers.append(.gust(GustFlow(
            start: x + w - r + seg, y: y, seg: seg, distance: -(len + seg),
            clip: CGRect(x: x + 8, y: y - 2, width: len - 3, height: 4),
            duration: 1.3 + Double(i) * 0.3, delay: Double(i) * 0.5,
            opacity: day ? 0.95 : 0.85
        )))
    }

    private static let funnel: [(Double, Double, Double)] = [
        (50, 13, 38), (54, 25, 27), (54, 37, 18), (51, 49, 11), (47, 61, 6.5), (45, 71, 3.5),
    ]

    private mutating func tornado() {
        let colour = grey
        let day = day
        layers.append(.still { c, t in
            for (cx, cy, rx) in Self.funnel {
                let e = Path(ellipseIn: CGRect(x: cx - rx, y: cy - rx * 0.28, width: 2 * rx, height: 2 * rx * 0.28))
                c.stroke(e.applying(t), with: .color(weatherHex(colour, day ? 0.35 : 0.25)), lineWidth: 3.2 * t.a)
            }
        })
        for (i, (cx, cy, rx)) in Self.funnel.enumerated() {
            let ry = rx * 0.28
            var ring = Path()
            ring.move(to: CGPoint(x: cx - rx, y: cy))
            var length = 0.0
            var last = CGPoint(x: cx - rx, y: cy)
            for s in 1...64 {
                let a = Double.pi - 2 * .pi * Double(s) / 64
                let p = CGPoint(x: cx + rx * cos(a), y: cy + ry * sin(a))
                ring.addLine(to: p)
                length += hypot(p.x - last.x, p.y - last.y)
                last = p
            }
            layers.append(.spin(Spinner(path: ring, length: length, colour: colour, duration: 1.1 + Double(i) * 0.12)))
        }
    }
}

// MARK: Motion

struct Faller {
    enum Shape {
        case drop(k: Double, width: Double)
        case pellet(r: Double, color: UInt32)
        case flake(r: Double, width: Double, color: UInt32)
    }

    enum Motion { case drop, flake, pellet }

    let shape: Shape
    let motion: Motion
    let x: Double
    let lane: (Double, Double)
    let duration: Double
    let delay: Double
    let opacity: Double
    let seed: UInt64
}

struct GustFlow {
    let start: Double
    let y: Double
    let seg: Double
    let distance: Double
    let clip: CGRect
    let duration: Double
    let delay: Double
    let opacity: Double
}

struct Spinner {
    let path: Path
    let length: Double
    let colour: UInt32
    let duration: Double
}

/// CSS cubic-bezier timing.
nonisolated struct CubicBezier {
    let x1, y1, x2, y2: Double

    func callAsFunction(_ x: Double) -> Double {
        guard x > 0 else { return 0 }
        guard x < 1 else { return 1 }
        var t = x
        for _ in 0..<8 {
            let dx = sample(t, x1, x2) - x
            let d = slope(t, x1, x2)
            if abs(dx) < 1e-5 || abs(d) < 1e-6 { break }
            t -= dx / d
        }
        t = min(max(t, 0), 1)
        return sample(t, y1, y2)
    }

    private func sample(_ t: Double, _ a: Double, _ b: Double) -> Double {
        3 * a * t * (1 - t) * (1 - t) + 3 * b * t * t * (1 - t) + t * t * t
    }

    private func slope(_ t: Double, _ a: Double, _ b: Double) -> Double {
        3 * a * (1 - t) * (1 - t) + 6 * (b - a) * t * (1 - t) + 3 * (1 - b) * t * t
    }
}

/// Linear interpolation through keyframes, each segment eased.
nonisolated private func keyframes(_ frames: [(Double, Double)], at p: Double, ease: (Double) -> Double = { $0 }) -> Double {
    guard let first = frames.first else { return 0 }
    if p <= first.0 { return first.1 }
    for (a, b) in zip(frames, frames.dropFirst()) where p <= b.0 {
        return a.1 + (b.1 - a.1) * ease((p - a.0) / (b.0 - a.0))
    }
    return frames.last!.1
}

nonisolated struct SeededRandom {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func nextSeed() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func next(in range: ClosedRange<Double>) -> Double {
        range.lowerBound + Double(nextSeed() >> 11) / Double(1 << 53) * (range.upperBound - range.lowerBound)
    }

    static func unit(_ seed: UInt64, _ n: Int) -> Double {
        var r = SeededRandom(seed: seed ^ UInt64(truncatingIfNeeded: n) &* 0x2545_F491_4F6C_DD1D)
        return r.next(in: 0...1)
    }
}

extension WeatherScene {
    private static let dropEase = CubicBezier(x1: 0.45, y1: 0, x2: 0.9, y2: 0.6)
    private static let pelletEase = CubicBezier(x1: 0.4, y1: 0, x2: 0.9, y2: 0.7)
    private static let drawEase = CubicBezier(x1: 0, y1: 0, x2: 0.58, y2: 1)
    private static let stormPeriod = 6.5

    /// The art's place in a 170 pt card, as the web's `.ico` box.
    static func transform(fits: Bool, side: Double = 170) -> CGAffineTransform {
        let w = min(side * 0.62, 110)
        let boxX = (side - w) / 2
        let boxY = 6.0
        let fit = fits ? 0.87 : 1
        let ox = boxX + w / 2
        let oy = boxY + w * 0.7
        let k = w / 100 * fit
        return CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: ox + (boxX - ox) * fit, ty: oy + (boxY - oy) * fit)
    }

    /// Draws the scene. `time` is nil with Reduce Motion: each moving part
    /// then holds the still pose the web gives it.
    func draw(in context: inout GraphicsContext, time: Double?) {
        let t = Self.transform(fits: condition.fits)
        for layer in layers {
            switch layer {
            case .still(let paint): paint(&context, t)
            case .fall(let f): drawFaller(f, &context, t, time)
            case .bolt: drawBolt(&context, t, time)
            case .flash: drawFlash(&context, t, time)
            case .gust(let g): drawGust(g, &context, t, time)
            case .spin(let s): drawSpinner(s, &context, t, time)
            }
        }
    }

    private static func cycle(_ time: Double, duration: Double, delay: Double) -> (n: Int, p: Double) {
        let elapsed = time + delay
        let n = Int((elapsed / duration).rounded(.down))
        return (n, elapsed / duration - Double(n))
    }

    private func drawFaller(_ f: Faller, _ context: inout GraphicsContext, _ t: CGAffineTransform, _ time: Double?) {
        var x = f.x
        var dx = 0.0, dy = 0.0, angle = 0.0, opacity = 1.0
        if let time {
            let (n, p) = Self.cycle(time, duration: f.duration, delay: f.delay)
            x = f.lane.0 + SeededRandom.unit(f.seed, n) * (f.lane.1 - f.lane.0)
            let fade: [(Double, Double)]
            switch f.motion {
            case .drop:
                let e = Self.dropEase(p)
                dx = -7.5 * e
                dy = 15.2 * e
                opacity = keyframes([(0, 0), (0.22, 1), (0.8, 1), (1, 0)], at: p, ease: { Self.dropEase($0) })
                fade = []
            case .pellet:
                let e = Self.pelletEase(p)
                dx = -3 * e
                dy = -2 + 19 * e
                opacity = keyframes([(0, 0), (0.18, 1), (0.85, 1), (1, 0)], at: p, ease: { Self.pelletEase($0) })
                fade = []
            case .flake:
                dx = keyframes([(0, 0), (0.5, 2), (1, -1)], at: p)
                dy = keyframes([(0, -2), (0.5, 6), (1, 15)], at: p)
                angle = keyframes([(0, 0), (0.5, 45), (1, 90)], at: p)
                fade = [(0, 0), (0.18, 1), (0.85, 1), (1, 0)]
            }
            if !fade.isEmpty { opacity = keyframes(fade, at: p) }
        } else {
            switch f.motion {
            case .drop: dx = -3.75; dy = 7.6
            case .flake: dx = 1; dy = 6
            case .pellet: dx = -1.5; dy = 8
            }
        }
        let origin = CGPoint(x: 0, y: Self.flakeY)
        let local = CGAffineTransform(translationX: -origin.x, y: -origin.y)
            .concatenating(CGAffineTransform(rotationAngle: angle * .pi / 180))
            .concatenating(CGAffineTransform(translationX: origin.x + dx + x, y: origin.y + dy))
        let m = local.concatenating(t)
        var c = context
        c.opacity = opacity * f.opacity
        switch f.shape {
        case .drop(let k, let width):
            var p = Path()
            p.move(to: CGPoint(x: 0, y: Self.base - 2))
            p.addLine(to: CGPoint(x: -4.2 * k, y: Self.base - 2 + 8.5 * k))
            c.stroke(p.applying(m), with: .color(weatherHex(0x00D2E0)), style: StrokeStyle(lineWidth: width * t.a, lineCap: .round))
        case .pellet(let r, let color):
            c.fill(Self.circle(0, Self.base + 2, r).applying(m), with: .color(weatherHex(color)))
        case .flake(let r, let width, let color):
            for a in [0.0, 60, 120] {
                var p = Path()
                p.move(to: CGPoint(x: 0, y: Self.flakeY - r))
                p.addLine(to: CGPoint(x: 0, y: Self.flakeY + r))
                let spoke = CGAffineTransform(translationX: 0, y: -Self.flakeY)
                    .concatenating(CGAffineTransform(rotationAngle: a * .pi / 180))
                    .concatenating(CGAffineTransform(translationX: 0, y: Self.flakeY))
                c.stroke(p.applying(spoke).applying(m), with: .color(weatherHex(color)), style: StrokeStyle(lineWidth: width * t.a, lineCap: .round))
            }
        }
    }

    private func drawBolt(_ context: inout GraphicsContext, _ t: CGAffineTransform, _ time: Double?) {
        let base = Self.base
        var zig = Path()
        zig.move(to: CGPoint(x: 4, y: base - 6))
        zig.addLine(to: CGPoint(x: -6, y: base + 10))
        zig.addLine(to: CGPoint(x: 4, y: base + 11))
        zig.addLine(to: CGPoint(x: -8, y: base + 30))
        var x = 50.0, flip = false, drawn = 1.0, opacity = 1.0
        if let time {
            let (n, p) = Self.cycle(time, duration: Self.stormPeriod, delay: 0)
            x = 40 + SeededRandom.unit(0xB017, n) * 18
            flip = SeededRandom.unit(0xF11B, n) < 0.5
            let since = p * Self.stormPeriod
            drawn = since < 0.2 ? Self.drawEase(since / 0.2) : 1
            opacity = keyframes([(0, 1), (0.05, 0.7), (0.07, 1), (0.2, 0.6), (1, 0.6)], at: p)
        }
        let local = CGAffineTransform(scaleX: flip ? -1 : 1, y: 1).concatenating(CGAffineTransform(translationX: x, y: 0))
        var c = context
        c.opacity = opacity
        c.stroke(
            zig.trimmedPath(from: 0, to: drawn).applying(local.concatenating(t)),
            with: .color(weatherHex(0xFFD600)),
            style: StrokeStyle(lineWidth: 3.8 * t.a, lineCap: .round, lineJoin: .round)
        )
    }

    private func drawFlash(_ context: inout GraphicsContext, _ t: CGAffineTransform, _ time: Double?) {
        guard let time else { return }
        let (_, p) = Self.cycle(time, duration: Self.stormPeriod, delay: 0)
        let opacity = keyframes([(0, 0), (0.015, 0.5), (0.04, 0.08), (0.065, 0.35), (0.12, 0), (1, 0)], at: p)
        guard opacity > 0 else { return }
        var c = context
        c.opacity = opacity
        c.fill(Self.cloudPath(Self.pc.x, Self.pc.y, Self.pc.w).applying(t), with: .color(.white))
    }

    private func drawGust(_ g: GustFlow, _ context: inout GraphicsContext, _ t: CGAffineTransform, _ time: Double?) {
        let shift: Double
        if let time {
            shift = g.distance * Self.cycle(time, duration: g.duration, delay: g.delay).p
        } else {
            shift = g.distance * 0.4
        }
        var line = Path()
        line.move(to: CGPoint(x: g.start + shift, y: g.y))
        line.addLine(to: CGPoint(x: g.start - g.seg + shift, y: g.y))
        context.drawLayer { c in
            c.clip(to: Path(g.clip).applying(t))
            c.stroke(line.applying(t), with: .color(.white.opacity(g.opacity)), style: StrokeStyle(lineWidth: 1.6 * t.a, lineCap: .round))
        }
    }

    private func drawSpinner(_ s: Spinner, _ context: inout GraphicsContext, _ t: CGAffineTransform, _ time: Double?) {
        let p = time.map { Self.cycle($0, duration: s.duration, delay: 0).p } ?? 0
        let unit = s.length / 100
        context.stroke(
            s.path.applying(t),
            with: .color(weatherHex(s.colour)),
            style: StrokeStyle(lineWidth: 3.2 * t.a, lineCap: .round, dash: [28 * unit * t.a, 72 * unit * t.a], dashPhase: p * 100 * unit * t.a)
        )
    }

    static func tempColor(_ c: Double, lightCard: Bool) -> Color {
        let hue: Double
        if c <= 10 {
            hue = 210 - 30 * max(0, min(1, (c + 10) / 20))
        } else {
            hue = 45 - 37 * max(0, min(1, (c - 10) / 25))
        }
        let s = c <= 10 ? 0.65 : 0.8
        let l = lightCard ? 0.36 : 0.58
        let h = hue.rounded()
        let chroma = (1 - abs(2 * l - 1)) * s
        let x = chroma * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1))
        let m = l - chroma / 2
        let rgb: (Double, Double, Double)
        switch h {
        case ..<60: rgb = (chroma, x, 0)
        case ..<120: rgb = (x, chroma, 0)
        case ..<180: rgb = (0, chroma, x)
        case ..<240: rgb = (0, x, chroma)
        case ..<300: rgb = (x, 0, chroma)
        default: rgb = (chroma, 0, x)
        }
        return Color(.sRGB, red: rgb.0 + m, green: rgb.1 + m, blue: rgb.2 + m, opacity: 1)
    }
}
