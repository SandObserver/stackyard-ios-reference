import SwiftUI

struct WeatherWidget: View {
    let item: Item
    @State private var live: WeatherReading?
    @State private var onScreen = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var city: String { live?.city ?? "San Francisco" }
    private var mapped: (WeatherCondition, String) {
        live.map { WeatherCondition.of(code: $0.code, condition: $0.condition) } ?? (.few, "Mostly Clear")
    }
    private var condition: String { mapped.1 }
    private var temp: Int { live?.temp ?? 21 }
    private var isDay: Bool { live?.isDay ?? true }
    private var celsius: Double { live?.units == "f" ? (Double(temp) - 32) * 5 / 9 : Double(temp) }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            art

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
                    .foregroundStyle(WeatherScene.tempColor(celsius, lightCard: isDay))
                    .lineLimit(1)
                    .frame(height: 42)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.bottom, 14)
        }
        .frame(width: 170, height: 170)
        .background(isDay ? Color.white : weatherHex(0x1C1C1E))
        .onScrollVisibilityChange(threshold: 0.05) { onScreen = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Weather")
        .accessibilityValue("\(city), \(condition), \(temp) degrees")
        .widgetPoll(item, endpoint: "weather", every: .seconds(600), into: $live)
    }
}

extension WeatherWidget {
    /// Moving parts step at 20 per second, as the web widget does, and stop
    /// off screen. Reduce Motion holds each part in its still pose.
    private var art: some View {
        let scene = WeatherScene(mapped.0, day: isDay)
        let still = reduceMotion || !scene.animates
        return TimelineView(.animation(minimumInterval: 1.0 / 20, paused: still || !onScreen)) { timeline in
            Canvas { context, _ in
                scene.draw(in: &context, time: still ? nil : timeline.date.timeIntervalSinceReferenceDate)
            }
        }
        .frame(width: 170, height: 170)
    }
}

nonisolated private struct WeatherReading: Decodable, Sendable {
    let temp: Int
    let units: String?
    let code: Int
    let condition: String?
    let isDay: Bool
    let city: String?
}

