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
                return BadgeVisual(tone: .red, text: "!", fill: nil, spoken: String(localized: "Needs attention"))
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
            return BadgeVisual(tone: .red, text: "!", fill: nil, spoken: String(localized: "Needs attention"))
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
    @Environment(\.colorScheme) private var scheme

    /// The web's badge fill: a palette name for the theme, a fixed name, or `#RRGGBB`.
    private var fillHex: String {
        let dark = scheme == .dark
        if let name = visual.fill, let hex = BadgePalette.hex(for: name, dark: dark) { return hex }
        switch visual.tone {
        case .red: return dark ? "#FF4245" : "#D70015"
        case .blue: return dark ? "#0091FF" : "#0040DD"
        case .green: return dark ? "#30D158" : "#238539"
        }
    }

    var body: some View {
        let hex = fillHex
        Text(visual.text)
            .font(.system(size: 16 * sc, weight: .medium))
            .monospacedDigit()
            .lineLimit(1)
            .foregroundStyle(BadgePalette.ink(on: hex))
            .padding(.horizontal, visual.text.isEmpty ? 0 : 7 * sc)
            .frame(minWidth: 24 * sc, minHeight: 24 * sc, maxHeight: 24 * sc)
            .background(Color(hex: hex) ?? .blue, in: Capsule())
            .offset(x: 11 * sc, y: -11 * sc)
            .accessibilityHidden(true)
    }
}

/// Stackyard's colour names, from ui/js/palette.js and badge-logic.js.
nonisolated enum BadgePalette {
    private static let hues: [String: (light: String, dark: String)] = [
        "red": ("#FF383C", "#FF4245"), "orange": ("#FF8D28", "#FF9230"), "yellow": ("#FFCC00", "#FFD600"),
        "green": ("#34C759", "#30D158"), "mint": ("#00C8B3", "#00DAC3"), "teal": ("#00C3D0", "#00D2E0"),
        "cyan": ("#00C0E8", "#3CD3FE"), "blue": ("#0088FF", "#0091FF"), "indigo": ("#6155F5", "#6D7CFF"),
        "purple": ("#CB30E0", "#DB34F2"), "pink": ("#FF2D55", "#FF375F"), "brown": ("#AC7F5E", "#B78A66"),
        "gray": ("#8E8E93", "#8E8E93"),
        "accent": ("#0071A4", "#00D2E0"), "success": ("#238539", "#30D158"), "warning": ("#C93400", "#FF9230"),
        "danger": ("#D70015", "#FF4245"), "info": ("#0040DD", "#0091FF"),
    ]

    static func hex(for name: String, dark: Bool) -> String? {
        if let pair = hues[name] { return dark ? pair.dark : pair.light }
        let digits = name.hasPrefix("#") ? String(name.dropFirst()) : name
        switch digits.count {
        case 6 where UInt32(digits, radix: 16) != nil: return "#" + digits
        case 3 where UInt32(digits, radix: 16) != nil: return "#" + digits.map { "\($0)\($0)" }.joined()
        default: return nil
        }
    }

    /// White if it reaches 4.5:1 on the fill, as the web decides. Otherwise
    /// #1C1C1E, or black where #1C1C1E falls short.
    static func ink(on hex: String) -> Color {
        guard let fill = luminance(hex) else { return .white }
        if ratio(1, fill) >= 4.5 { return .white }
        let graphite = luminance("#1C1C1E") ?? 0
        return ratio(graphite, fill) >= 4.5 ? Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255) : .black
    }

    private static func ratio(_ a: Double, _ b: Double) -> Double {
        (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    private static func luminance(_ hex: String) -> Double? {
        let digits = String(hex.dropFirst())
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        func linear(_ shift: UInt32) -> Double {
            let channel = Double((value >> shift) & 0xFF) / 255
            return channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
    }
}
