import SwiftUI

/// The web dashboard's lit plate: a body gradient in OKLCH, top and bottom rim
/// lights, side shades and hairline inner edges.
struct PlateFinish: View {
    let fill: Color
    let corner: CGFloat
    var hairline = false
    @Environment(\.self) private var environment

    var body: some View {
        let base = fill.resolve(in: environment)
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            let shape = RoundedRectangle(cornerRadius: corner, style: .continuous).path(in: rect)
            context.clip(to: shape)
            context.fill(Path(rect), with: .linearGradient(
                Gradient(stops: [
                    .init(color: Self.shifted(base, by: 1), location: 0.04),
                    .init(color: Color(base), location: 0.5),
                    .init(color: Self.shifted(base, by: -1), location: 0.96),
                ]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))

            let white = Color.white, black = Color.black
            Self.ellipse(context, center: CGPoint(x: size.width / 2, y: 0), rx: size.width * 0.46, ry: size.height * 0.02,
                         stops: [.init(color: white.opacity(0.6), location: 0), .init(color: white.opacity(0.25), location: 0.45), .init(color: white.opacity(0), location: 1)])
            Self.ellipse(context, center: CGPoint(x: size.width / 2, y: size.height), rx: size.width * 0.46, ry: size.height * 0.016,
                         stops: [.init(color: white.opacity(0.35), location: 0), .init(color: white.opacity(0.14), location: 0.45), .init(color: white.opacity(0), location: 1)])
            for x in [0, size.width] {
                Self.ellipse(context, center: CGPoint(x: x, y: size.height / 2), rx: size.width * 0.012, ry: size.height * 0.25,
                             stops: [.init(color: black.opacity(0.19), location: 0), .init(color: black.opacity(0), location: 1)])
            }

            if hairline {
                context.stroke(shape, with: .color(black.opacity(0.1)), lineWidth: 1)
            } else {
                Self.innerEdge(context, shape: shape, offset: 0.5, color: white.opacity(0.18))
                Self.innerEdge(context, shape: shape, offset: -0.5, color: white.opacity(0.1))
            }
        }
    }

    /// CSS radial-gradient with separate radii: an ellipse scaled from a circle.
    private static func ellipse(_ context: GraphicsContext, center: CGPoint, rx: CGFloat, ry: CGFloat, stops: [Gradient.Stop]) {
        guard rx > 0, ry > 0 else { return }
        var c = context
        c.translateBy(x: center.x, y: center.y)
        c.scaleBy(x: 1, y: ry / rx)
        let r = CGRect(x: -rx, y: -rx, width: 2 * rx, height: 2 * rx)
        c.fill(Path(ellipseIn: r), with: .radialGradient(Gradient(stops: stops), center: .zero, startRadius: 0, endRadius: rx))
    }

    /// CSS inset box-shadow with no blur: the band between the shape and the shape moved by the offset.
    private static func innerEdge(_ context: GraphicsContext, shape: Path, offset: CGFloat, color: Color) {
        var band = shape
        band.addPath(shape.offsetBy(dx: 0, dy: offset))
        context.fill(band, with: .color(color), style: FillStyle(eoFill: true))
    }

    /// The web's oklch(from c calc(l ± (.03 + l * .05)) c h).
    private static func shifted(_ c: Color.Resolved, by sign: Float) -> Color {
        let r = c.linearRed, g = c.linearGreen, b = c.linearBlue
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        var L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let A = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let B = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        L += sign * (0.03 + L * 0.05)
        let l2 = pow(L + 0.3963377774 * A + 0.2158037573 * B, 3)
        let m2 = pow(L - 0.1055613458 * A - 0.0638541728 * B, 3)
        let s2 = pow(L - 0.0894841775 * A - 1.2914855480 * B, 3)
        func clamp(_ v: Float) -> Double { Double(min(max(v, 0), 1)) }
        return Color(.sRGBLinear,
                     red: clamp(4.0767416621 * l2 - 3.3077115913 * m2 + 0.2309699292 * s2),
                     green: clamp(-1.2684380046 * l2 + 2.6097574011 * m2 - 0.3413193965 * s2),
                     blue: clamp(-0.0041960863 * l2 - 0.7034186147 * m2 + 1.7076147010 * s2),
                     opacity: Double(c.opacity))
    }
}
