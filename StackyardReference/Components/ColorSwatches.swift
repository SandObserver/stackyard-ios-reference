import SwiftUI

/// Twelve colours in a fixed grid of six columns, then a row with any
/// non-colour styles and the system colour well. Every colour choice uses
/// this one shape. A selection is a palette name, a style keyword or a hex value.
struct ColorSwatches: View {
    struct Swatch: Identifiable {
        let value: String
        let title: String
        /// Nil for a palette name, which follows Light and Dark mode.
        var color: Color?
        var id: String { value }
    }

    struct Style: Identifiable {
        let value: String
        let title: String
        var id: String { value }
    }

    @Binding var selection: String
    let swatches: [Swatch]
    var styles: [Style] = []
    @Environment(\.colorScheme) private var colorScheme

    private var isCustom: Bool {
        !swatches.contains { same($0.value) } && !styles.contains { same($0.value) }
    }

    private func same(_ value: String) -> Bool { value.caseInsensitiveCompare(selection) == .orderedSame }

    var body: some View {
        Grid(horizontalSpacing: 10, verticalSpacing: 12) {
            ForEach(0..<(swatches.count + 5) / 6, id: \.self) { row in
                GridRow {
                    ForEach(swatches[(row * 6)..<min(swatches.count, row * 6 + 6)]) { swatch in
                        swatchButton(swatch)
                    }
                }
            }
            GridRow {
                Group {
                    if styles.isEmpty {
                        Text("Custom Color")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityHidden(true)
                    } else {
                        stylePicker
                    }
                }
                .gridCellColumns(5)
                customButton
            }
        }
        .padding(.vertical, 6)
    }

    private func ring(selected: Bool) -> some View {
        Circle().strokeBorder(selected ? Color.primary : .clear, lineWidth: 2.5)
    }

    private func swatchButton(_ swatch: Swatch) -> some View {
        Button {
            selection = swatch.value
        } label: {
            Circle()
                .fill(swatch.color ?? Palette.color(swatch.value, dark: colorScheme == .dark) ?? .gray)
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                .padding(4)
                .overlay(ring(selected: same(swatch.value)))
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(swatch.title)
        .accessibilityAddTraits(same(swatch.value) ? .isSelected : [])
    }

    private var stylePicker: some View {
        Picker("Style", selection: Binding<String?> {
            styles.first { same($0.value) }?.value
        } set: {
            if let value = $0 { selection = value }
        }) {
            ForEach(styles) { style in
                Text(style.title).tag(Optional(style.value))
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    private var customButton: some View {
        ColorPicker("Custom Color", selection: Binding {
            Palette.color(selection, dark: colorScheme == .dark) ?? Color(hex: selection) ?? .blue
        } set: {
            selection = $0.hexString
        }, supportsOpacity: false)
        .labelsHidden()
        .frame(maxWidth: .infinity, minHeight: 44)
        .overlay {
            ring(selected: isCustom)
                .aspectRatio(1, contentMode: .fit)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .accessibilityAddTraits(isCustom ? .isSelected : [])
    }
}

extension ColorSwatches {
    /// The twelve palette hues.
    static let hues: [Swatch] = ["red", "orange", "yellow", "green", "mint", "teal", "cyan", "blue", "indigo", "purple", "pink", "brown"]
        .map { Swatch(value: $0, title: Palette.title($0)) }

    /// Badge colours. Each passes 4.5:1 with its text in both themes. Purple
    /// fails in Light, so gray takes its place. Red, orange, green and blue
    /// are the badge-tuned role colours.
    static let badges: [Swatch] = {
        let order = ["danger", "warning", "yellow", "success", "mint", "teal", "cyan", "info", "indigo", "pink", "brown", "gray"]
        let titles = ["danger": String(localized: "Red"), "warning": String(localized: "Orange"), "success": String(localized: "Green"), "info": String(localized: "Blue")]
        return order.map { name in
            Swatch(value: name, title: titles[name].map { String(localized: String.LocalizationValue($0)) } ?? Palette.title(name))
        }
    }()

    /// Wallpaper colours, stored as hex: six neutrals, then six hues.
    static let wallpaper: [Swatch] = [
        ("#000000", String(localized: "Black")), ("#1c1c1e", String(localized: "Dark Gray")), ("#3a3a3c", String(localized: "Graphite")),
        ("#8e8e93", String(localized: "Gray")), ("#d1d1d6", String(localized: "Silver")), ("#f2f2f7", String(localized: "Light Gray")),
        ("#3b0d0f", String(localized: "Dark Red")), ("#4a2a06", String(localized: "Dark Orange")), ("#0f3a1d", String(localized: "Dark Green")),
        ("#06353a", String(localized: "Dark Teal")), ("#0a2540", String(localized: "Dark Blue")), ("#2a1250", String(localized: "Dark Purple")),
    ].map { Swatch(value: $0.0, title: String(localized: String.LocalizationValue($0.1)), color: Color(hex: $0.0) ?? .black) }

    static let tileStyles: [Style] = [
        Style(value: "auto", title: String(localized: "Auto")),
        Style(value: "dark", title: String(localized: "Dark")),
        Style(value: "light", title: String(localized: "White")),
        Style(value: "clear", title: String(localized: "Clear")),
    ]
}
