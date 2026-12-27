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

    @State private var picking = false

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
                        HStack(spacing: 8) {
                            ForEach(styles) { styleButton($0) }
                        }
                    }
                }
                .gridCellColumns(5)
                customButton
            }
        }
        .padding(.vertical, 6)
        .sheet(isPresented: $picking) {
            SystemColorPicker(color: Palette.color(selection, dark: colorScheme == .dark) ?? Color(hex: selection) ?? .blue) {
                selection = $0.hexString
            }
            .presentationDetents([.medium, .large])
        }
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

    private func styleButton(_ style: Style) -> some View {
        Button {
            selection = style.value
        } label: {
            Text(style.title)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(same(style.value) ? Color.accentColor : Color(.tertiarySystemFill), in: Capsule())
                .foregroundStyle(same(style.value) ? Color.white : Color.primary)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(same(style.value) ? .isSelected : [])
    }

    /// A rainbow ring around the custom colour, the size of a swatch.
    private var customButton: some View {
        Button {
            picking = true
        } label: {
            Circle()
                .strokeBorder(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center), lineWidth: 4)
                .overlay {
                    if isCustom {
                        Circle()
                            .fill(Color(hex: selection) ?? .clear)
                            .padding(7)
                    }
                }
                .padding(4)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Custom Color")
        .accessibilityAddTraits(isCustom ? .isSelected : [])
    }
}

/// The system colour picker, as a sheet.
private struct SystemColorPicker: UIViewControllerRepresentable {
    let color: Color
    let onPick: (Color) -> Void

    func makeUIViewController(context: Context) -> UIColorPickerViewController {
        let picker = UIColorPickerViewController()
        picker.supportsAlpha = false
        picker.selectedColor = UIColor(color)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIColorPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, UIColorPickerViewControllerDelegate {
        let onPick: (Color) -> Void
        init(onPick: @escaping (Color) -> Void) { self.onPick = onPick }

        func colorPickerViewController(_ picker: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
            onPick(Color(uiColor: color))
        }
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
