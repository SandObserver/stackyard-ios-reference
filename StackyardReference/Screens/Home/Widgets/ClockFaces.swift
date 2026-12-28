import CoreText
import SwiftUI
import UIKit

/// The fonts the Captain face uses, read from the bundled WOFF2 files.
enum ClockFonts {
    static func font(_ file: String, size: CGFloat) -> UIFont {
        guard let descriptor = descriptors[file] else { return .systemFont(ofSize: size) }
        return CTFontCreateWithFontDescriptor(descriptor, size, nil) as UIFont
    }

    private static let descriptors: [String: CTFontDescriptor] = {
        var out: [String: CTFontDescriptor] = [:]
        for name in ["patrick-hand", "vazirmatn-400", "vazirmatn-600", "zcool-kuaile"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "woff2"),
                  let data = try? Data(contentsOf: url),
                  let list = CTFontManagerCreateFontDescriptorsFromData(data as CFData) as? [CTFontDescriptor],
                  let first = list.first
            else { continue }
            out[name] = first
        }
        return out
    }()
}

/// The dashboard language's two-digit numbers and dates, as the web widget's clock-date.js.
struct ClockText {
    let language: String
    let zone: TimeZone

    var locale: Locale { Locale(identifier: language) }
    var script: String { String(language.split(separator: "-").first ?? "en") }
    var rtl: Bool { script == "fa" }

    private var calendar: Calendar {
        var c = Calendar(identifier: script == "fa" ? .persian : .gregorian)
        c.timeZone = zone
        c.locale = locale
        return c
    }

    func parts(_ date: Date) -> (hour: Int, minute: Int) {
        let p = calendar.dateComponents([.hour, .minute], from: date)
        return (p.hour ?? 0, p.minute ?? 0)
    }

    func two(_ n: Int) -> String {
        let f = NumberFormatter()
        f.locale = locale
        f.minimumIntegerDigits = 2
        f.usesGroupingSeparator = false
        return f.string(from: NSNumber(value: n)) ?? String(format: "%02d", n)
    }

    func hm(_ date: Date) -> String {
        let p = parts(date)
        return "\(two(p.hour)):\(two(p.minute))"
    }

    private func style(_ template: String, _ date: Date) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.calendar = calendar
        f.timeZone = zone
        f.setLocalizedDateFormatFromTemplate(template)
        return f.string(from: date)
    }

    func weekday(_ date: Date) -> String { style("EEEE", date) }

    func dateWithYear(_ date: Date) -> String {
        script == "fa" ? persianDate(date, month: "MMMM") : style("dMMMMy", date)
    }

    func shortFull(_ date: Date) -> String {
        script == "fa" ? "\(style("EEE", date)) \(persianDate(date, month: "MMM"))" : style("EEEdMMM", date)
    }

    func shortDate(_ date: Date) -> String {
        script == "fa" ? persianDate(date, month: "MMM") : style("dMMM", date)
    }

    func longFull(_ date: Date) -> String {
        script == "fa" ? "\(weekday(date)) \(persianDate(date, month: "MMMM"))" : style("EEEEdMMMM", date)
    }

    func shortWeekday(_ date: Date) -> String { style("EEE", date) }

    func shortFullNoYear(_ date: Date) -> String {
        script == "fa" ? "\(style("EEE", date)) \(persianDate(date, month: "MMM", year: false))" : style("EEEdMMM", date)
    }

    func shortDateNoYear(_ date: Date) -> String {
        script == "fa" ? persianDate(date, month: "MMM", year: false) : style("dMMM", date)
    }

    /// Day, month and the Shahanshahi year, which is the solar year plus 1180.
    private func persianDate(_ date: Date, month: String, year withYear: Bool = true) -> String {
        let f = NumberFormatter()
        f.locale = locale
        f.usesGroupingSeparator = false
        let p = calendar.dateComponents([.day, .year], from: date)
        let day = f.string(from: NSNumber(value: p.day ?? 1)) ?? ""
        guard withYear else { return "\(day) \(style(month, date))" }
        let year = f.string(from: NSNumber(value: (p.year ?? 0) + 1180)) ?? ""
        return "\(day) \(style(month, date)) \(year)"
    }

    func spoken(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = AppLanguage.locale
        f.calendar = calendar
        f.timeZone = zone
        let h24 = [.zeroToTwentyThree, .oneToTwentyFour].contains(Locale.current.hourCycle)
        f.setLocalizedDateFormatFromTemplate(h24 ? "Hmm" : "hmma")
        return "\(f.string(from: date)), \(longFull(date))"
    }

    /// The Captain line for a date. Keep the literal search: the Persian line
    /// joins a zero-width non-joiner to the brace, and any other search misses it.
    func captain(_ date: Date) -> String {
        captainLine.replacingOccurrences(of: "{weekday}", with: weekday(date), options: .literal)
    }

    var captainLine: String { WidgetText.t("clock", "ui.captainLine") }
}

// MARK: Digital

/// The web's digital.html: hours over minutes, with the overlap in a third colour.
struct DigitalClockFace: View {
    let date: Date
    let text: ClockText
    let showDate: Bool
    @Environment(\.colorScheme) private var scheme

    private static let font = UIFont.monospacedDigitSystemFont(ofSize: 80, weight: .medium)

    var body: some View {
        let dark = scheme == .dark
        let p = text.parts(date)
        let hh = text.two(p.hour), mm = text.two(p.minute)
        let (hy, my): (CGFloat, CGFloat) = showDate ? (82, 116) : (88, 124)
        ZStack(alignment: .bottom) {
            Canvas { context, size in
                let k = size.width / 148
                let t = CGAffineTransform(translationX: -2.5, y: -1).concatenating(CGAffineTransform(scaleX: k, y: k))
                let minutes = Self.glyphs(mm, x: 52, baseline: my).applying(t)
                let hours = Self.glyphs(hh, x: 12, baseline: hy).applying(t)
                context.fill(minutes, with: .color(dark ? hex(0xFE3A86) : hex(0xE0246F)))
                context.fill(hours, with: .color(dark ? hex(0x3FBCF2) : hex(0x0A84C8)))
                var overlap = context
                overlap.clip(to: minutes)
                overlap.fill(hours, with: .color(dark ? hex(0x633680) : hex(0x4A2470)))
            }
            .environment(\.layoutDirection, .leftToRight)
            if showDate {
                ViewThatFits(in: .horizontal) {
                    dateLine(text.shortFull(date))
                    dateLine(text.shortDate(date))
                    dateLine(text.shortDate(date)).minimumScaleFactor(11 / 13.77)
                }
                .padding(.horizontal, 10.2)
                .padding(.bottom, 13.77)
            }
        }
        .frame(width: 170, height: 170)
    }

    private func dateLine(_ s: String) -> some View {
        Text(s)
            .font(.system(size: 13.77, weight: .medium))
            .foregroundStyle(scheme == .dark ? Color.white.opacity(0.55) : Color.black.opacity(0.55))
            .lineLimit(1)
    }

    /// The string's glyph outlines, starting at `x` on `baseline`, in SVG space.
    static func glyphs(_ string: String, x: CGFloat, baseline: CGFloat) -> Path {
        let attributed = NSAttributedString(string: string, attributes: [.font: font])
        let line = CTLineCreateWithAttributedString(attributed)
        let path = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let runFont = attributes[kCTFontAttributeName as String].map { $0 as! CTFont } ?? font as CTFont
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
            for i in 0..<count {
                guard let outline = CTFontCreatePathForGlyph(runFont, glyphs[i], nil) else { continue }
                let place = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: x + positions[i].x, ty: baseline)
                path.addPath(outline, transform: place)
            }
        }
        return Path(path)
    }
}

private func hex(_ v: UInt32, _ opacity: Double = 1) -> Color {
    Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255, opacity: opacity)
}

// MARK: Captain

/// The web's captain.html: a speech bubble with the weekday, the time and the
/// date, over a wall and a beer glass that follow the time of day.
struct CaptainClockFace: View {
    let date: Date
    let text: ClockText
    let showDate: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var beer = Double.random(in: 0.22...0.92)
    @State private var shown = false

    private static let bx = 22.0, by = 22.0, bw = 262.0, br = 18.0
    private static let leadH = 40.0, timeSize = 90.0, dateSize = 25.0, leadSize = 24.0, leadMin = 22.0
    private static let mw = bw - 18, mx = (306 - mw) / 2, cx = 153.0
    private static let artScale = max(170 / 306.0, 170 / 300.0)

    private struct Palette {
        let wall, wood, beer, hi, foam, foamLo: UInt32
    }

    private static func palette(hour: Int) -> Palette {
        switch hour {
        case 6..<10: Palette(wall: 0xDDB656, wood: 0xCC8A2E, beer: 0xF2C64C, hi: 0xF9DC8A, foam: 0xFFFFFF, foamLo: 0xE4DAE6)
        case 10..<17: Palette(wall: 0xD8AF4F, wood: 0xC8852B, beer: 0xF0C24A, hi: 0xF8DA86, foam: 0xFFFFFF, foamLo: 0xE3D9E6)
        case 17..<20: Palette(wall: 0xD59A5C, wood: 0xB06F2C, beer: 0xEBB24A, hi: 0xF5CF86, foam: 0xFFF6EC, foamLo: 0xE6D3CF)
        case 20...: Palette(wall: 0x33405F, wood: 0x6A4526, beer: 0xC9A04A, hi: 0xDDBD72, foam: 0xE4E0E8, foamLo: 0xB8B3C4)
        default: Palette(wall: 0x1E2539, wood: 0x3E2A1A, beer: 0x8C7238, hi: 0xA58A4C, foam: 0xA9A6B2, foamLo: 0x8A8796)
        }
    }

    private var wordsFont: String {
        switch text.script {
        case "fa": "vazirmatn-400"
        case "zh": "zcool-kuaile"
        default: "patrick-hand"
        }
    }

    private var timeFont: String { text.script == "fa" ? "vazirmatn-600" : "patrick-hand" }

    private static func width(_ s: String, _ file: String, _ size: CGFloat) -> CGFloat {
        (s as NSString).size(withAttributes: [.font: ClockFonts.font(file, size: size)]).width
    }

    private static func fit(_ width: CGFloat, _ size: CGFloat, _ max: CGFloat, _ min: CGFloat = 0) -> CGFloat {
        guard width > 0 else { return size }
        return Swift.max(min, Swift.min(size, size * max / width))
    }

    private static func split(_ line: String) -> [String] {
        guard let comma = line.firstIndex(where: { "،,，".contains($0) }),
              let space = line[comma...].firstIndex(of: " ")
        else { return [line] }
        return [String(line[..<space]), String(line[line.index(after: space)...])]
    }

    private struct Layout {
        var rows: [String]
        var leadSize: CGFloat
        var leadH: CGFloat
        var leadW: CGFloat
        var timeBase: CGFloat
        var dateBase: CGFloat
        var bottom: CGFloat
        var timeSize: CGFloat
        var advance: CGFloat
        var colon: CGFloat
        var dateText: String
        var dateSize: CGFloat
    }

    private func layout(line: String, figures: String) -> Layout {
        let words = wordsFont
        func fitRows(_ rows: [String]) -> CGFloat {
            Self.fit(rows.map { Self.width($0, words, Self.leadSize) }.max() ?? 0, Self.leadSize, Self.bw - 30, Self.leadMin)
        }
        var rows = [line]
        var size = fitRows(rows)
        if Self.width(line, words, size) > Self.bw - 29 {
            rows = Self.split(line)
            size = fitRows(rows)
        }
        let leadH = Self.leadH + Double(rows.count - 1) * size * 1.15
        let leadW = (rows.map { Self.width($0, words, size) }.max() ?? 0) + 30
        let y2 = Self.by + leadH - 8
        let timeBase = y2 + 14 + Self.timeSize * 0.72
        let dateBase = showDate ? timeBase + 18 + Self.dateSize * 0.74 : timeBase
        let digits = figures.unicodeScalars.contains { (0x6F0...0x6F9).contains($0.value) } ? "۰۱۲۳۴۵۶۷۸۹" : "0123456789"
        func slots(_ s: CGFloat) -> (CGFloat, CGFloat) {
            (digits.map { Self.width(String($0), timeFont, s) }.max()! * 0.9, Self.width(":", timeFont, s) * 1.05)
        }
        var timeSize = Self.timeSize
        var (adv, colon) = slots(timeSize)
        let total = adv * 4 + colon
        if total > Self.mw - 36 {
            timeSize = Self.fit(total, timeSize, Self.mw - 36)
            (adv, colon) = slots(timeSize)
        }
        let dateText = text.dateWithYear(date)
        let dateSize = Self.fit(Self.width(dateText, words, Self.dateSize), Self.dateSize, Self.bw - 30, 11 / Self.artScale)
        return Layout(
            rows: rows, leadSize: size, leadH: leadH, leadW: leadW, timeBase: timeBase, dateBase: dateBase,
            bottom: dateBase + 14, timeSize: timeSize, advance: adv, colon: colon, dateText: dateText, dateSize: dateSize
        )
    }

    var body: some View {
        let hour = text.parts(date).hour
        let colours = Self.palette(hour: hour)
        let line = text.captain(date)
        let figures = text.hm(date)
        let l = layout(line: line, figures: figures)
        let ink = hex(0x111111)
        let soft = contrast == .increased ? ink : hex(0x5A5650)
        let mirror = text.rtl

        ZStack(alignment: .topLeading) {
            room(colours)
                .scaleEffect(x: mirror ? -1 : 1, y: 1)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: hour)
            bubbles(l, ink: ink)
                .scaleEffect(x: mirror ? -1 : 1, y: 1)
            ForEach(Array(l.rows.enumerated()), id: \.offset) { i, row in
                label(row, font: wordsFont, size: l.leadSize, colour: ink, x: x(Self.bx + l.leadW / 2), baseline: Self.by + 12 + 22 * 0.74 + Double(i) * l.leadSize * 1.15)
            }
            time(figures, l, ink: ink)
            if showDate {
                label(l.dateText, font: wordsFont, size: l.dateSize, colour: soft, x: x(Self.cx), baseline: l.dateBase)
            }
        }
        .frame(width: 306, height: 300, alignment: .topLeading)
        .scaleEffect(Self.artScale)
        .frame(width: 170, height: 170)
        .clipped()
        .environment(\.layoutDirection, .leftToRight)
        .opacity(shown ? 1 : 0)
        .onAppear {
            withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.24)) { shown = true }
        }
        .onChange(of: figures) {
            withAnimation(reduceMotion ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.45)) {
                beer = Double.random(in: 0.22...0.92)
            }
        }
    }

    private func x(_ value: CGFloat) -> CGFloat { text.rtl ? 306 - value : value }

    private func label(_ s: String, font: String, size: CGFloat, colour: Color, x: CGFloat, baseline: CGFloat) -> some View {
        let ui = ClockFonts.font(font, size: size)
        return Text(s)
            .font(Font(ui as CTFont))
            .foregroundStyle(colour)
            .lineLimit(1)
            .fixedSize()
            .environment(\.layoutDirection, text.rtl ? .rightToLeft : .leftToRight)
            .position(x: x, y: baseline - ui.ascender + ui.lineHeight / 2)
    }

    private func time(_ figures: String, _ l: Layout, ink: Color) -> some View {
        let ui = ClockFonts.font(timeFont, size: l.timeSize)
        var start = x(Self.cx) - (l.advance * 4 + l.colon) / 2
        var slots: [Slot] = []
        for c in figures {
            let w = c == ":" ? l.colon : l.advance
            let base = c == ":" ? l.timeBase - l.timeSize * 0.07 : l.timeBase
            slots.append(Slot(figure: String(c), x: start + w / 2, y: base - ui.ascender + ui.lineHeight / 2))
            start += w
        }
        return ForEach(Array(slots.enumerated()), id: \.offset) { _, slot in
            FigureSlot(figure: slot.figure, font: Font(ui as CTFont), ink: ink, still: reduceMotion)
                .position(x: slot.x, y: slot.y)
        }
    }

    private func bubbles(_ l: Layout, ink: Color) -> some View {
        let stroke = contrast == .increased ? 6.4 : 4.4
        let ty = Self.by + l.leadH / 2 + 6
        var tail = Path()
        tail.move(to: CGPoint(x: Self.bx + 14, y: ty - 8))
        tail.addLine(to: CGPoint(x: Self.bx + 18, y: ty + 8))
        tail.addLine(to: CGPoint(x: -8, y: ty + 30))
        tail.closeSubpath()
        let lead = Path(roundedRect: CGRect(x: Self.bx, y: Self.by, width: l.leadW, height: l.leadH), cornerRadius: Self.br)
        let mainTop = Self.by + l.leadH - 8
        let main = Path(roundedRect: CGRect(x: Self.mx, y: mainTop, width: Self.mw, height: l.bottom - mainTop), cornerRadius: Self.br)
        return Canvas { context, _ in
            for shape in [tail, lead, main] {
                context.fill(shape, with: .color(.white))
                context.stroke(shape, with: .color(ink), style: StrokeStyle(lineWidth: stroke, lineJoin: .round))
            }
            for shape in [tail, lead, main] { context.fill(shape, with: .color(.white)) }
        }
        .frame(width: 306, height: 300)
    }

    private func room(_ c: Palette) -> some View {
        let level = beer
        return Canvas { context, _ in
            context.fill(Path(CGRect(x: 0, y: 0, width: 306, height: 300)), with: .color(hex(c.wall)))
            if let grain = context.resolveSymbol(id: "grain") {
                var g = context
                g.blendMode = .multiply
                var y = 0.0
                while y < 300 {
                    var x = 0.0
                    while x < 306 {
                        g.draw(grain, in: CGRect(x: x, y: y, width: 32, height: 32))
                        x += 32
                    }
                    y += 32
                }
            }
            let ink = hex(0x111111)
            context.fill(Path(CGRect(x: -2, y: 282, width: 310, height: 20)), with: .color(hex(c.wood)))
            for (y, w) in [(282.5, 2.2), (296.0, 2.0)] {
                var rule = Path()
                rule.move(to: CGPoint(x: -2, y: y))
                rule.addLine(to: CGPoint(x: 308, y: y))
                context.stroke(rule, with: .color(ink), style: StrokeStyle(lineWidth: w, lineJoin: .round))
            }
            var glass = Path()
            glass.move(to: CGPoint(x: 236, y: 236))
            glass.addLine(to: CGPoint(x: 266, y: 236))
            glass.addLine(to: CGPoint(x: 264, y: 282))
            glass.addLine(to: CGPoint(x: 238, y: 282))
            glass.closeSubpath()
            var inside = context
            inside.clip(to: glass)
            inside.fill(glass, with: .color(.white.opacity(0.32)))
            inside.translateBy(x: 0, y: -31 * level)
            inside.fill(Path(CGRect(x: 236, y: 279, width: 30, height: 60)), with: .color(hex(c.beer)))
            inside.fill(Path(CGRect(x: 253, y: 283, width: 4, height: 60)), with: .color(hex(c.hi)))
            inside.fill(Path(CGRect(x: 236, y: 272, width: 30, height: 8)), with: .color(hex(c.foam)))
            inside.fill(Path(CGRect(x: 255, y: 272, width: 11, height: 8)), with: .color(hex(c.foamLo)))
            var surface = Path()
            surface.move(to: CGPoint(x: 236, y: 280))
            surface.addLine(to: CGPoint(x: 266, y: 280))
            inside.stroke(surface, with: .color(ink), lineWidth: 1.6)
            context.stroke(glass, with: .color(ink), style: StrokeStyle(lineWidth: 2.4, lineJoin: .round))
        } symbols: {
            Image("ClockGrain").resizable().frame(width: 32, height: 32).tag("grain")
        }
        .frame(width: 306, height: 300)
    }
}

private struct Slot {
    let figure: String
    let x: CGFloat
    let y: CGFloat
}

/// One figure of the Captain time. A changed figure leaves upward and the new one rises in, as on the web.
private struct FigureSlot: View {
    let figure: String
    let font: Font
    let ink: Color
    let still: Bool

    var body: some View {
        ZStack {
            Text(figure)
                .font(font)
                .foregroundStyle(ink)
                .fixedSize()
                .id(figure)
                .transition(still ? .opacity : .asymmetric(insertion: .roll(12), removal: .roll(-12)))
        }
        .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.24), value: figure)
    }
}

private struct Roll: ViewModifier {
    let rise: CGFloat
    let active: Bool

    func body(content: Content) -> some View {
        content
            .offset(y: active ? rise : 0)
            .opacity(active ? 0 : 1)
            .blur(radius: active ? 2 : 0)
    }
}

private extension AnyTransition {
    static func roll(_ rise: CGFloat) -> AnyTransition {
        .modifier(active: Roll(rise: rise, active: true), identity: Roll(rise: rise, active: false))
    }
}
