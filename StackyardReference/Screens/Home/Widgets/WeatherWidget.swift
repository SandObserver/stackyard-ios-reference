import SwiftUI

struct WeatherWidget: View {
    let item: Item
    @State private var live: WeatherReading?
    @State private var failure: WidgetFailure?
    @State private var onScreen = true
    @State private var fetchedAt: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.serverClient) private var client
    @Environment(\.openURL) private var openURL
    @AppStorage(PrefKey.demoWidgetData) private var demoWidgetData = false
    @AppStorage(PrefKey.reduceTransparency) private var reduceTransparency = false
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @State private var peek = false
    @State private var hovering = false
    @State private var peekTask: Task<Void, Never>?

    private var demo: Bool { live == nil && (client == nil || demoWidgetData) }
    private var pending: Bool { live == nil && !demo }
    private var shownFailure: WidgetFailure? { demo ? nil : failure }

    private var city: String { live == nil ? "San Francisco" : live?.city ?? "" }
    private var mapped: (WeatherCondition, String) {
        live.map { WeatherCondition.of(code: $0.code, condition: $0.condition) } ?? (.few, WidgetText.t("weather", "ui.mostlyClear"))
    }
    private var condition: String { mapped.1 }
    private var temp: Int { live?.temp ?? 21 }
    private var isDay: Bool { live?.isDay ?? true }
    private var celsius: Double { live?.units == "f" ? (Double(temp) - 32) * 5 / 9 : Double(temp) }

    private var link: URL? {
        let href = item.raw["widgetConfig"]?.objectValue?["href"]?.stringValue ?? ""
        guard !href.isEmpty, ForeignImport.isSafeLinkUrl(href) else { return nil }
        return URL(string: href)
    }

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            linked(card)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(pending ? shownFailure?.line ?? WidgetText.t("weather", "widget.label") : spoken(at: timeline.date))
                .accessibilityValue(pending ? "" : shownFailure?.line ?? "")
                .overlay(alignment: .topTrailing) { alertBadge }
        }
        .onHover { hovering = $0 }
        .widgetPoll(item, endpoint: "weather", every: .seconds(600), into: Binding(
            get: { live },
            set: { live = $0; fetchedAt = .now }
        ), failure: $failure)
        .announcesFailure(shownFailure, loaded: live != nil, name: item.label.isEmpty ? WidgetText.t("weather", "widget.label") : item.label)
    }

    @ViewBuilder private func linked(_ content: some View) -> some View {
        if let link {
            Button { openURL(link) } label: { content.contentShape(.rect) }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isLink)
        } else {
            content
        }
    }

    private var card: some View {
        let stale = live != nil && shownFailure != nil
        return ZStack(alignment: .bottomLeading) {
            Group {
                if pending { placeholderArt } else { art }
            }
            .staleData(stale)

            VStack(alignment: .leading, spacing: 2) {
                Group {
                    Text(condition)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isDay ? weatherHex(0x2C2C2E) : .white)
                        .lineLimit(1)
                        .minimumScaleFactor(11.0 / 15.0)
                    Text("\u{2066}\(WidgetText.number(temp))°\u{2069}")
                        .font(.system(size: 42, weight: .bold))
                        .monospacedDigit()
                        .tracking(-0.42)
                        .foregroundStyle(WeatherScene.tempColor(celsius, lightCard: isDay))
                        .lineLimit(1)
                        .frame(height: 42)
                }
                .redacted(reason: pending ? .placeholder : [])
                .staleData(stale)
                if let shownFailure {
                    WidgetFailureCaption(failure: shownFailure)
                        .padding(.top, 3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.bottom, 14)
        }
        .frame(width: 170, height: 170)
        .background(isDay ? Color.white : weatherHex(0x1C1C1E))
        .environment(\.colorScheme, isDay ? .light : .dark)
        .onScrollVisibilityChange(threshold: 0.05) { onScreen = $0 }
    }

    private var alert: WeatherAlert? { (live?.alerts ?? []).first(where: \.valid) }

    private static let levelInk: [UInt32] = [0, 0xFFD600, 0xFF9230, 0xFF4245, 0xDB34F2, 0xB78A66]
    private static let levelInkDay: [UInt32] = [0, 0xA88300, 0xE05A00, 0xFF4245, 0xDB34F2, 0xB78A66]

    @ViewBuilder private var alertBadge: some View {
        if let alert, let level = alert.level {
            let ink = isDay ? weatherHex(0x2C2C2E) : Color.white
            let accent = weatherHex((isDay ? Self.levelInkDay : Self.levelInk)[level])
            let icon = Image(alert.kind == "uv" ? "sy-uv" : "sy-air")
                .resizable()
                .scaledToFit()
                .symbolRenderingMode(.palette)
                .foregroundStyle(ink, accent)
                .frame(width: 18, height: 18)
            let value = WidgetText.number(alert.value ?? 0)
            let solid = reduceTransparency || systemReduceTransparency
            ZStack(alignment: .topTrailing) {
                icon
                    .frame(width: 32, height: 32)
                    .contentShape(.rect)
                    .onTapGesture { showPeek() }
                    .padding(.top, 4)
                    .padding(.trailing, 4)
                HStack(spacing: 5) {
                    Text(WidgetText.t("weather", alert.kind == "uv" ? "ui.uvShort" : "ui.airShort", ["value": value]))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ink)
                        .lineLimit(1)
                        .fixedSize()
                        .frame(height: 18)
                    icon
                }
                .padding(.vertical, 5)
                .padding(.leading, 10)
                .padding(.trailing, 5)
                .background {
                    ZStack {
                        if !solid { Capsule().fill(.ultraThinMaterial) }
                        Capsule().fill(isDay ? Color.white.opacity(0.82) : weatherHex(0x3A3A3C, 0.82))
                    }
                    .shadow(color: .black.opacity(isDay ? 0.12 : 0.4), radius: 3, y: 1)
                }
                .padding(.top, 2)
                .padding(.trailing, 2)
                .opacity(peek || hovering ? 1 : 0)
                .allowsHitTesting(false)
                .animation(reduceMotion ? nil : .timingCurve(0.25, 0.1, 0.25, 1, duration: 0.2), value: peek || hovering)
            }
            .environment(\.colorScheme, isDay ? .light : .dark)
            .staleData(live != nil && shownFailure != nil)
            .accessibilityHidden(true)
        }
    }

    private func showPeek() {
        peek = true
        peekTask?.cancel()
        peekTask = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { peek = false }
        }
    }

    private var placeholderArt: some View {
        Circle()
            .fill(Color(.quaternaryLabel))
            .frame(width: 55, height: 55)
            .position(x: 85, y: 54.5)
            .frame(width: 170, height: 170)
    }

    private func spoken(at now: Date) -> String {
        let shown = "\(WidgetText.number(temp))\(live?.units == "f" ? "°F" : "°C")"
        let place = city.isEmpty ? WidgetText.t("weather", "ui.currentLocation") : city
        let summary = WidgetText.t("weather", "ui.summary", [
            "place": place,
            "condition": condition,
            "temp": live?.usedFeels == true ? WidgetText.t("weather", "ui.feelsLikeTemp", ["temp": shown]) : shown,
        ])
        let alerts = (live?.alerts ?? []).filter(\.valid)
        let withAlerts = alerts.reduce(summary) { text, alert in
            WidgetText.t("weather", "ui.withAlert", ["summary": text, "alert": alert.spoken])
        }
        let sources: [String] = switch live?.source ?? "" {
        case "openweather": [WidgetText.t("weather", "ui.sourceOpenWeather")] + (alerts.isEmpty ? [] : [WidgetText.t("weather", "ui.sourceAir")])
        case "openmeteo": [WidgetText.t("weather", "ui.sourceOpenMeteo")]
        default: []
        }
        let updated = WidgetText.t("weather", "ui.updated", ["summary": withAlerts, "time": Self.since(fetchedAt ?? now, now: now)])
        return sources.reduce(updated) { text, source in
            WidgetText.t("weather", "ui.withSource", ["text": text, "source": source])
        }
    }

    private static func since(_ then: Date, now: Date) -> String {
        let s = max(0, Int((now.timeIntervalSince(then)).rounded()))
        if s < 45 { return String(localized: "just now") }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: AppLanguage.code)
        formatter.unitsStyle = .short
        formatter.dateTimeStyle = .named
        var parts = DateComponents()
        if s < 3600 {
            parts.minute = -Int((Double(s) / 60).rounded())
        } else if s < 86400 {
            parts.hour = -Int((Double(s) / 3600).rounded())
        } else {
            parts.day = -Int((Double(s) / 86400).rounded())
        }
        return formatter.localizedString(from: parts)
    }
}

extension WeatherWidget {
    /// Moving parts step at 20 per second, as the web widget does, and stop
    /// off screen. Reduce Motion holds each part in its still pose.
    private var art: some View {
        let scene = WeatherScene(mapped.0, day: isDay)
        let still = reduceMotion || PowerState.shared.lowPower || !scene.animates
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
    let usedFeels: Bool?
    let source: String?
    let alerts: [WeatherAlert]?
}

nonisolated private struct WeatherAlert: Decodable, Sendable {
    let kind: String?
    let value: Double?
    let band: String?
    let level: Int?

    private static let bands: [String: String] = [
        "moderate": "ui.moderate", "high": "ui.high", "veryHigh": "ui.veryHigh", "extreme": "ui.extreme",
        "sensitive": "ui.sensitive", "unhealthy": "ui.unhealthy", "veryUnhealthy": "ui.veryUnhealthy",
        "hazardous": "ui.hazardous", "poor": "ui.poor", "veryPoor": "ui.veryPoor", "extremelyPoor": "ui.extremelyPoor",
    ]

    var valid: Bool {
        (kind == "uv" || kind == "air") && value?.isFinite == true && band.flatMap { Self.bands[$0] } != nil
            && (1...5).contains(level ?? 0)
    }

    var spoken: String {
        let vars: [String: Any] = [
            "value": WidgetText.number(value ?? 0),
            "level": WidgetText.t("weather", band.flatMap { Self.bands[$0] } ?? ""),
        ]
        return WidgetText.t("weather", kind == "uv" ? "ui.uvAlert" : "ui.airAlert", vars)
    }
}

