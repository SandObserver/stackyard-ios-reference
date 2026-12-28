import SwiftUI

/// A menu of common intervals plus Custom. Custom shows minute and second
/// wheels below the menu, clamped to the allowed range.
struct IntervalPicker: View {
    let title: String
    /// Nil means never, when `allowsNever` is set.
    @Binding var seconds: Int?
    let presets: [Int]
    let range: ClosedRange<Int>
    var allowsNever = false
    var fallback = 60
    @State private var custom: Bool?

    private static let neverTag = 0
    private static let customTag = -1

    private var isCustom: Bool {
        custom ?? seconds.map { !presets.contains($0) } ?? false
    }

    private var menuSelection: Binding<Int> {
        Binding {
            if isCustom { return Self.customTag }
            return seconds ?? Self.neverTag
        } set: { tag in
            switch tag {
            case Self.customTag:
                custom = true
                if seconds == nil { seconds = fallback }
            case Self.neverTag:
                custom = false
                seconds = nil
            default:
                custom = false
                seconds = tag
            }
        }
    }

    var body: some View {
        Picker(title, selection: menuSelection) {
            if allowsNever { Text("Never").tag(Self.neverTag) }
            ForEach(presets, id: \.self) { Text(Self.duration($0)).tag($0) }
            Divider()
            Text(isCustom ? String(localized: "Custom (\(Self.duration(seconds ?? fallback)))") : String(localized: "Custom")).tag(Self.customTag)
        }
        .tint(Color.accessibleSecondary)
        .pickerStyle(.menu)
        if isCustom {
            HStack(spacing: 0) {
                wheel(selection: minutesBinding, values: Array(range.lowerBound / 60...range.upperBound / 60), unit: "min")
                wheel(selection: secondsBinding, values: Array(0...59), unit: "sec")
            }
            .frame(height: 150)
            .accessibilityElement(children: .contain)
        }
    }

    private func wheel(selection: Binding<Int>, values: [Int], unit: LocalizedStringKey) -> some View {
        Picker(unit, selection: selection) {
            ForEach(values, id: \.self) { Text("\($0) \(Text(unit))").tag($0) }
        }
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity)
        .clipped()
    }

    private var current: Int { seconds ?? fallback }

    private var minutesBinding: Binding<Int> {
        Binding { current / 60 } set: { seconds = clamp($0 * 60 + current % 60) }
    }

    private var secondsBinding: Binding<Int> {
        Binding { current % 60 } set: { seconds = clamp(current / 60 * 60 + $0) }
    }

    private func clamp(_ value: Int) -> Int { min(range.upperBound, max(range.lowerBound, value)) }

    static func duration(_ seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }
}
