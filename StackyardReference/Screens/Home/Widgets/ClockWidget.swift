import SwiftUI

struct ClockWidget: View {
    let item: Item

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(ConfigStore.self) private var store
    @State private var onScreen = true

    private var config: [String: JSONValue] { item.raw["widgetConfig"]?.objectValue ?? [:] }

    private var timeZone: TimeZone? {
        let id = config["clockTimezone"]?.stringValue ?? ""
        return id.isEmpty ? .current : TimeZone(identifier: id)
    }

    private var showDate: Bool { config["clockShowDate"]?.boolValue != false }

    private var style: String { config["clockStyle"]?.stringValue ?? "digital" }

    var body: some View {
        Group {
            if let zone = timeZone {
                if style == "analog" {
                    analog(zone)
                } else {
                    TimelineView(.everyMinute) { timeline in
                        let text = ClockText(language: store.config.settings.language, zone: zone)
                        Group {
                            if style == "captain" {
                                CaptainClockFace(date: timeline.date, text: text, showDate: showDate)
                            } else {
                                DigitalClockFace(date: timeline.date, text: text, showDate: showDate)
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(style == "captain" ? captainSpoken(timeline.date, text) : text.spoken(timeline.date))
                    }
                }
            } else {
                unknown
            }
        }
        .frame(width: 170, height: 170)
    }

    private func analog(_ zone: TimeZone) -> some View {
        TimelineView(.everyMinute) { minute in
            let text = ClockText(language: store.config.settings.language, zone: zone)
            let label = showDate
                ? DateLabel(full: text.shortFullNoYear(minute.date), weekday: text.shortWeekday(minute.date), day: text.shortDateNoYear(minute.date))
                : nil
            Group {
                if onScreen && !reduceMotion {
                    TimelineView(schedule) { timeline in
                        face(at: timeline.date, zone: zone, label: label)
                    }
                } else {
                    face(at: minute.date, zone: zone, label: label)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text.spoken(minute.date))
        }
        .onScrollVisibilityChange(threshold: 0.05) { onScreen = $0 }
    }

    private var unknown: some View {
        Text(WidgetText.t("clock", "ui.unknownZone"))
            .font(.footnote)
            .foregroundStyle(Color.accessibleSecondary)
    }

    private var schedule: PeriodicTimelineSchedule {
        let start = Date(timeIntervalSinceReferenceDate: Date.now.timeIntervalSinceReferenceDate.rounded(.down))
        return .periodic(from: start, by: 0.066)
    }

    private func face(at date: Date, zone: TimeZone, label: DateLabel?) -> some View {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        let h = Double(parts.hour ?? 0)
        let m = Double(parts.minute ?? 0)
        let s = Double(parts.second ?? 0)
        let fraction = reduceMotion ? 0 : Double(parts.nanosecond ?? 0) / 1_000_000_000
        let hands = Hands(
            hour: (h.truncatingRemainder(dividingBy: 12) + m / 60) * 30,
            minute: (m + s / 60) * 6,
            second: (s + fraction) * 6
        )
        let dark = colorScheme == .dark
        let ink = contrast == .increased ? Color.black : Color.black.opacity(0.6)
        let seconds = !reduceMotion
        return Canvas { context, _ in
            Self.draw(in: &context, hands: hands, label: label, dark: dark, ink: ink, seconds: seconds)
        }
        .frame(width: 170, height: 170)
    }

    private func captainSpoken(_ date: Date, _ text: ClockText) -> String {
        [text.captain(date), text.hm(date), showDate ? text.dateWithYear(date) : ""]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

nonisolated private struct Hands: Sendable {
    var hour: Double
    var minute: Double
    var second: Double
}

nonisolated private struct DateLabel: Sendable {
    var full: String
    var weekday: String
    var day: String
}

extension ClockWidget {
    nonisolated private static let viewBox = 200.0
    nonisolated private static let faceSize = 146.0
    nonisolated private static let inset = 12.0

    nonisolated private static let minuteColor = rgb(0xFE3A86)
    nonisolated private static let hourColor = rgb(0x3FBCF2)
    nonisolated private static let secondColor = rgb(0xFDA632)
    nonisolated private static let minuteHourColor = rgb(0x633680)
    nonisolated private static let minuteSecondColor = rgb(0xF00F14)
    nonisolated private static let hourSecondColor = rgb(0x577C40)
    nonisolated private static let allThreeColor = rgb(0x5F2123)
    nonisolated private static let dotColor = rgb(0x1C1C1E)
    nonisolated private static let darkDialColor = rgb(0xE5E5EA)

    nonisolated private static func rgb(_ hex: UInt32) -> Color {
        Color(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    nonisolated private static func draw(in context: inout GraphicsContext, hands: Hands, label: DateLabel?, dark: Bool, ink: Color, seconds: Bool) {
        let v = viewBox
        let c = v / 2
        let dist = v * 0.085
        let tickColor = dark ? darkDialColor : Color.white

        context.translateBy(x: inset, y: inset)
        context.scaleBy(x: faceSize / v, y: faceSize / v)

        if dark {
            let r = v * 0.49
            context.fill(Path(ellipseIn: CGRect(x: c - r, y: c - r, width: r * 2, height: r * 2)), with: .color(darkDialColor))
        }

        func disc(_ degrees: Double, _ radius: Double) -> Path {
            let rad = degrees * .pi / 180
            let x = c + dist * sin(rad)
            let y = c - dist * cos(rad)
            return Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        }

        func tick(_ degrees: Double, _ radius: Double) {
            let outer = c - dist - radius
            var line = Path()
            line.move(to: CGPoint(x: c, y: outer + v * 0.05))
            line.addLine(to: CGPoint(x: c, y: outer))
            let turn = CGAffineTransform(translationX: c, y: c)
                .rotated(by: degrees * .pi / 180)
                .translatedBy(x: -c, y: -c)
            context.stroke(
                line.applying(turn),
                with: .color(tickColor),
                style: StrokeStyle(lineWidth: v * 0.014, lineCap: .round)
            )
        }

        let plainLines = label.map { layout($0, ink: ink, in: context) } ?? []
        let blackLines = label.map { layout($0, ink: .black, in: context) } ?? []
        let whiteLines = label.map { layout($0, ink: .white, in: context) } ?? []

        func date(_ lines: [DateLine], clips: [Path] = []) {
            guard !lines.isEmpty else { return }
            var layer = context
            for clip in clips { layer.clip(to: clip) }
            for line in lines {
                layer.draw(line.text, in: line.rect)
            }
        }

        func fill(_ path: Path, _ color: Color, clips: [Path] = []) {
            var layer = context
            for clip in clips { layer.clip(to: clip) }
            layer.fill(path, with: .color(color))
        }

        let minuteRadius = v * 0.345
        let hourRadius = v * 0.30
        let secondRadius = v * 0.255
        let minute = disc(hands.minute, minuteRadius)
        let hour = disc(hands.hour, hourRadius)
        let second = disc(hands.second, secondRadius)

        date(plainLines)

        fill(minute, minuteColor)
        date(blackLines, clips: [minute])
        tick(hands.minute, minuteRadius)

        fill(hour, hourColor)
        fill(hour, minuteHourColor, clips: [minute])
        date(blackLines, clips: [hour])
        date(whiteLines, clips: [hour, minute])
        tick(hands.hour, hourRadius)

        if seconds {
            fill(second, secondColor)
            fill(second, minuteSecondColor, clips: [minute])
            fill(second, hourSecondColor, clips: [hour])
            fill(second, allThreeColor, clips: [minute, hour])
            date(blackLines, clips: [second])
            date(whiteLines, clips: [second, hour])
            tick(hands.second, secondRadius)
        }

        let dot = v * 0.022
        context.fill(Path(ellipseIn: CGRect(x: c - dot, y: c - dot, width: dot * 2, height: dot * 2)), with: .color(dotColor))
    }

    nonisolated private struct DateLine {
        var text: GraphicsContext.ResolvedText
        var rect: CGRect
    }

    nonisolated private static func layout(_ label: DateLabel, ink: Color, in context: GraphicsContext) -> [DateLine] {
        let v = viewBox
        let size = max(v * 0.072, 11 * v / faceSize)
        let maxWidth = v * 0.48
        let baseline = v - v * 0.085
        let bounds = CGSize(width: v * 4, height: v)

        func line(_ string: String, baseline y: Double) -> (DateLine, Double) {
            let text = context.resolve(
                Text(string)
                    .font(.system(size: size, weight: .medium))
                    .foregroundStyle(ink)
            )
            let measured = text.measure(in: bounds)
            let top = y - text.firstBaseline(in: bounds)
            let rect = CGRect(x: v / 2 - measured.width / 2, y: top, width: measured.width, height: measured.height)
            return (DateLine(text: text, rect: rect), measured.width)
        }

        let full = line(label.full, baseline: baseline)
        if full.1 <= maxWidth { return [full.0] }
        let day = line(label.day, baseline: baseline)
        let weekday = line(label.weekday, baseline: baseline - v * 0.072 * 1.15)
        return [day.0, weekday.0]
    }
}
