import SwiftUI

nonisolated struct BadgeReading: Sendable, Equatable {
    var value: Double?
    var values: [Double]?
    var failed = false
}

/// What a tile's badge shows. Same order as the web's computeBadgeVisual:
/// failing health, a firing label, activity, a fixed label, then the green
/// healthy dot.
nonisolated struct BadgeVisual: Equatable, Sendable {
    enum Tone: Sendable { case red, blue, green }

    let tone: Tone
    let text: String
    let fill: String?
    let spoken: String

    static func of(_ item: Item, settings: ConfigSettings, unhealthy: Set<String>, badges: [String: BadgeReading], items: [Item]) -> BadgeVisual? {
        if item.kind == .folder {
            let children = item.children.compactMap { id in items.first { $0.id == id } }
            if children.contains(where: { unhealthy.contains($0.id) }) {
                return BadgeVisual(tone: .red, text: "!", fill: nil, spoken: "Needs attention")
            }
            let total = children.compactMap { badges[$0.id]?.value }.reduce(0, +)
            return total >= 1 ? count(total, fill: nil) : nil
        }
        let server = settings.raw["server"]?.objectValue ?? [:]
        let hideHealthy = server["hideHealthyBadge"]?.boolValue != false
        let checks = server["healthChecks"]?.boolValue != false
        let monitoring = item.raw["monitoring"]?.objectValue ?? [:]
        let activity = monitoring["activity"]?.objectValue ?? [:]
        let custom = activity["custom"]?.objectValue ?? [:]
        let fixed = monitoring["staticBadge"]?.objectValue ?? [:]
        let hasHealthCheck = checks && (item.healthCheckEnabled || item.raw["container"] != nil)
        let reading = badges[item.id]

        if unhealthy.contains(item.id) {
            return BadgeVisual(tone: .red, text: "!", fill: nil, spoken: "Needs attention")
        }
        if activity["combine"]?.boolValue != true,
           let labels = activity["labels"]?.arrayValue, let values = reading?.values {
            for (index, label) in labels.prefix(values.count).enumerated() {
                guard let raw = label.objectValue, let path = raw["path"]?.stringValue, !path.isEmpty else { continue }
                let value = values[index]
                if value.isFinite, value >= minimum(raw["min"]) {
                    return count(value, fill: raw["color"]?.stringValue)
                }
            }
        }
        if let value = reading?.value, value >= minimum(custom["min"]) {
            return count(value, fill: custom["color"]?.stringValue)
        }
        if fixed["enabled"]?.boolValue == true, let label = fixed["label"]?.stringValue, !label.isEmpty {
            return BadgeVisual(tone: .blue, text: String(label.prefix(10)), fill: fixed["color"]?.stringValue, spoken: label)
        }
        if !hideHealthy, hasHealthCheck {
            return BadgeVisual(tone: .green, text: "", fill: nil, spoken: "Healthy")
        }
        return nil
    }

    private static func minimum(_ raw: JSONValue?) -> Double {
        let n = (raw?.doubleValue ?? 1).rounded(.down)
        return n > 1 ? n : 1
    }

    private static func count(_ value: Double, fill: String?) -> BadgeVisual {
        let text = value > 99 ? "99+" : String(Int(value))
        return BadgeVisual(tone: .blue, text: text, fill: fill, spoken: "\(text) pending")
    }
}

extension EnvironmentValues {
    @Entry var homeScale: Double = 1
}

/// The pill at the top-trailing corner of a home tile.
struct TileBadge: View {
    let visual: BadgeVisual
    @Environment(\.homeScale) private var sc

    private var background: Color {
        if let fill = visual.fill, let color = Color(hex: fill) { return color }
        switch visual.tone {
        case .red: return Color(.systemRed)
        case .blue: return Color(.systemBlue)
        case .green: return Color.success
        }
    }

    private var ink: Color {
        if let fill = visual.fill, Color(hex: fill) != nil { return Color.inkWithMostContrast(onHex: fill) }
        return .white
    }

    var body: some View {
        Text(visual.text)
            .font(.system(size: 16 * sc, weight: .medium))
            .monospacedDigit()
            .lineLimit(1)
            .foregroundStyle(ink)
            .padding(.horizontal, visual.text.isEmpty ? 0 : 7 * sc)
            .frame(minWidth: 24 * sc, minHeight: 24 * sc, maxHeight: 24 * sc)
            .background(background, in: Capsule())
            .offset(x: 11 * sc, y: -11 * sc)
            .accessibilityHidden(true)
    }
}
