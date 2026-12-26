import SwiftUI

struct WeatherWidget: View {
    let item: Item
    @State private var live: WeatherReading?

    private var city: String { live?.city ?? "San Francisco" }
    private var condition: String { live.map { WeatherReading.label(code: $0.code, condition: $0.condition) } ?? "Mostly Clear" }
    private var temp: Int { live?.temp ?? 21 }
    private var isDay: Bool { live?.isDay ?? true }
    private var celsius: Double { live?.units == "f" ? (Double(temp) - 32) * 5 / 9 : Double(temp) }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Canvas { context, _ in
                WeatherArt.drawFew(in: &context, day: isDay)
            }
            .frame(width: 170, height: 170)

            VStack(alignment: .leading, spacing: 2) {
                Text(condition)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isDay ? weatherHex(0x2C2C2E) : .white)
                    .lineLimit(1)
                    .minimumScaleFactor(11.0 / 15.0)
                Text("\(temp)°")
                    .font(.system(size: 42, weight: .bold))
                    .monospacedDigit()
                    .tracking(-0.42)
                    .foregroundStyle(WeatherArt.tempColor(celsius, lightCard: isDay))
                    .lineLimit(1)
                    .frame(height: 42)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.bottom, 14)
        }
        .frame(width: 170, height: 170)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Weather")
        .accessibilityValue("\(city), \(condition), \(temp) degrees")
        .widgetPoll(item, endpoint: "weather", every: .seconds(600), into: $live)
    }
}

nonisolated private struct WeatherReading: Decodable, Sendable {
    let temp: Int
    let units: String?
    let code: Int
    let condition: String?
    let isDay: Bool
    let city: String?

    /// Same mapping as the web widget's mapCode.
    static func label(code: Int, condition: String?) -> String {
        switch code {
        case 0: return "Clear"
        case 1: return "Mostly Clear"
        case 2: return "Partly Cloudy"
        case 3: return "Cloudy"
        case 4: return condition == "ash" ? "Volcanic Ash" : "Smoke"
        case 5: return "Haze"
        default: break
        }
        if condition == "sand" { return "Sand" }
        switch code {
        case 6...9, 30...35: return "Dust"
        case 10: return "Mist"
        case 18: return "Squalls"
        case 19: return "Tornado"
        case 45: return "Fog"
        case 48: return "Rime Fog"
        case 56, 57: return "Freezing Drizzle"
        case 51...55: return "Drizzle"
        case 66, 67: return "Freezing Rain"
        case 68, 69: return "Rain and Snow"
        case 61...65: return "Rain"
        case 77: return "Snow Grains"
        case 79: return "Sleet"
        case 80...82: return "Showers"
        case 71...76: return "Snow"
        case 85, 86: return "Snow Showers"
        case 96, 99: return "Hailstorm"
        case 95...: return "Thunderstorm"
        default: return "Cloudy"
        }
    }
}

nonisolated private func weatherHex(_ hex: UInt32, _ opacity: Double = 1) -> Color {
    Color(
        .sRGB,
        red: Double((hex >> 16) & 0xFF) / 255,
        green: Double((hex >> 8) & 0xFF) / 255,
        blue: Double(hex & 0xFF) / 255,
        opacity: opacity
    )
}

nonisolated private enum WeatherArt {
    static let size: CGFloat = 170

    static var transform: CGAffineTransform {
        let w = min(size * 0.62, 110)
        let boxX = (size - w) / 2
        let boxY: CGFloat = 6
        let fit: CGFloat = 0.87
        let ox = boxX + w / 2
        let oy = boxY + w * 0.7
        let k = w / 100 * fit
        return CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: ox + (boxX - ox) * fit, ty: oy + (boxY - oy) * fit)
    }

    static func circle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
    }

    static func cloudPath(x: CGFloat, y: CGFloat, w: CGFloat) -> Path {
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

    static let maria: [(CGFloat, CGFloat, CGFloat)] = [
        (-0.32, -0.28, 0.26), (-0.08, -0.44, 0.16), (-0.46, 0.06, 0.18),
        (0.3, -0.02, 0.2), (0.4, 0.22, 0.13), (-0.04, 0.42, 0.14),
    ]
    static let pits: [(CGFloat, CGFloat, CGFloat)] = [(0.5, -0.36, 0.06), (0.12, 0.08, 0.05), (0.2, 0.56, 0.06)]

    static func drawOrb(in context: inout GraphicsContext, day: Bool, cx: CGFloat, cy: CGFloat, r: CGFloat) {
        let t = transform
        let k = t.a
        if day {
            context.fill(circle(cx, cy, r).applying(t), with: .color(weatherHex(0xFF9230)))
            context.stroke(
                circle(cx, cy, r * 0.95).applying(t),
                with: .color(weatherHex(0xFFD600, 0.55)),
                lineWidth: r * 0.1 * k
            )
        } else {
            context.fill(circle(cx, cy, r).applying(t), with: .color(.white.opacity(0.92)))
            context.drawLayer { layer in
                layer.opacity = 0.22
                layer.addFilter(.blur(radius: k))
                for (x, y, s) in maria {
                    layer.fill(circle(cx + x * r, cy + y * r, s * r).applying(t), with: .color(weatherHex(0x8E8E93)))
                }
            }
            for (x, y, s) in pits {
                context.fill(circle(cx + x * r, cy + y * r, s * r).applying(t), with: .color(weatherHex(0x8E8E93, 0.35)))
            }
        }
    }

    static func drawFew(in context: inout GraphicsContext, day: Bool) {
        let t = transform
        let k = t.a
        let orb = (cx: CGFloat(77), cy: CGFloat(35), r: CGFloat(37))
        drawOrb(in: &context, day: day, cx: orb.cx, cy: orb.cy, r: orb.r)

        let cloud = cloudPath(x: 2, y: 18, w: 96).applying(t)
        let layers: [(UInt32, Double)] = day
            ? [(0xFFFFFF, 0.5), (0x8E8E93, 0.15), (0x0091FF, 0.06)]
            : [(0x8E8E93, 0.35), (0x0091FF, 0.06)]
        context.drawLayer { glass in
            glass.clip(to: cloud)
            glass.drawLayer { glow in
                glow.addFilter(.blur(radius: 5 * k))
                drawOrb(in: &glow, day: day, cx: orb.cx, cy: orb.cy, r: orb.r)
            }
            for (hex, opacity) in layers {
                glass.fill(cloud, with: .color(weatherHex(hex, opacity)))
            }
        }
        context.stroke(cloud, with: .color(.white.opacity(day ? 0.45 : 0.22)), lineWidth: 1.8 * k)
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
