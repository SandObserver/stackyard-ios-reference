import SwiftUI

/// One row of presets, then a row with any non-colour styles and the custom
/// colour editor. A selection is a palette name, a style keyword or a hex value.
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
        !shown.contains { same($0.value) } && !styles.contains { same($0.value) }
    }

    private func same(_ value: String) -> Bool { value.caseInsensitiveCompare(selection) == .orderedSame }

    @State private var width: CGFloat = 0

    private var shown: ArraySlice<Swatch> {
        let fit = width > 0 ? Int((width + 10) / 54) : 6
        return swatches.prefix(max(2, min(6, fit)))
    }

    var body: some View {
        Group {
            if swatches.isEmpty {
                HStack(spacing: 10) {
                    styleCell
                    customButton.frame(width: 44)
                }
            } else {
                Grid(horizontalSpacing: 10, verticalSpacing: 12) {
                    GridRow {
                        ForEach(shown) { swatchButton($0) }
                    }
                    GridRow {
                        styleCell.gridCellColumns(shown.count - 1)
                        customButton
                    }
                }
            }
        }
        .padding(.vertical, 6)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        if editing {
            ColorEditor(hex: $selection)
        }
    }

    @ViewBuilder private var styleCell: some View {
        if styles.isEmpty {
            Text("Custom Color")
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
        } else {
            stylePicker
        }
    }

    private func ring(selected: Bool) -> some View {
        Circle().strokeBorder(selected ? Color.primary : .clear, lineWidth: 2.5)
    }

    private func swatchButton(_ swatch: Swatch) -> some View {
        Button {
            selection = swatch.value
            if editing { withAnimation(.snappy) { editing = false } }
        } label: {
            Circle()
                .fill(swatch.color ?? Palette.color(swatch.value, dark: colorScheme == .dark) ?? .gray)
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                .padding(4)
                .overlay(ring(selected: same(swatch.value) && !editing))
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

    @State private var editing = false

    private var shownColor: Color {
        Palette.color(selection, dark: colorScheme == .dark) ?? Color(hex: selection) ?? .blue
    }

    private var customButton: some View {
        Button {
            if !isCustom { selection = shownColor.hexString }
            withAnimation(.snappy) { editing.toggle() }
        } label: {
            Circle()
                .fill(isCustom || editing ? shownColor : .clear)
                .padding(4)
                .background(Circle().strokeBorder(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center), lineWidth: 3))
                .padding(4)
                .overlay(ring(selected: isCustom || editing))
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Custom Color"))
        .accessibilityAddTraits(isCustom || editing ? .isSelected : [])
    }
}

struct ColorEditor: View {
    @Binding var hex: String
    @State private var written: String?
    @State private var writtenAt = Date.distantPast
    @State private var pending: Task<Void, Never>?
    @State private var hue: Double = 0
    @State private var saturation: Double = 1
    @State private var brightness: Double = 1
    @State private var draft = ""

    private var current: Color { Color(hue: hue / 360, saturation: saturation, brightness: brightness) }

    var body: some View {
        controls
    }

    @ViewBuilder private var controls: some View {
        TickSlider(value: channel($hue), range: 0...360, minimumImage: "sy-hue-lo", maximumImage: "sy-hue-hi", minimumEffect: .bounce.down, maximumEffect: .bounce.down, trackColors: stride(from: 0.0, through: 1.0, by: 1.0 / 6).map { Color(hue: $0, saturation: 1, brightness: 1) })
            .accessibilityLabel(Text("Hue"))
        TickSlider(value: channel($saturation), minimumImage: "sy-sat-lo", maximumImage: "sy-sat-hi", minimumEffect: .bounce.down, maximumEffect: .bounce.up.byLayer, trackColors: [Color(hue: hue / 360, saturation: 0, brightness: brightness), Color(hue: hue / 360, saturation: 1, brightness: brightness)])
            .accessibilityLabel(Text("Saturation"))
        TickSlider(value: channel($brightness), minimumImage: "sy-bright-lo", maximumImage: "sy-bright-hi", minimumEffect: .bounce.down, maximumEffect: .bounce.up.byLayer, trackColors: [.black, Color(hue: hue / 360, saturation: 1, brightness: 1)])
            .accessibilityLabel(Text("Brightness"))
        LabeledContent("Color Code") {
            TextField("Color Code", text: $draft, prompt: Text(verbatim: "#RRGGBB"))
                .multilineTextAlignment(.trailing)
                .monospaced()
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .onSubmit(commitDraft)
        }
        .onAppear(perform: load)
        .onChange(of: hex) { _, value in
            if value != written, value.caseInsensitiveCompare(current.hexString) != .orderedSame { load() }
        }
        .onDisappear(perform: write)
    }

    private func channel(_ value: Binding<Double>) -> Binding<Double> {
        Binding {
            value.wrappedValue
        } set: {
            value.wrappedValue = $0
            draft = current.hexString
            pending?.cancel()
            if Date().timeIntervalSince(writtenAt) > 0.15 {
                write()
            } else {
                pending = Task {
                    try? await Task.sleep(for: .milliseconds(150))
                    if !Task.isCancelled { write() }
                }
            }
        }
    }

    private func write() {
        let value = current.hexString
        writtenAt = Date()
        guard value != hex else { return }
        written = value
        hex = value
    }

    private func load() {
        draft = hex
        guard let color = Color(hex: hex) else { return }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        if s > 0 { hue = h * 360 }
        saturation = s
        brightness = b
    }

    private func commitDraft() {
        var text = draft.trimmingCharacters(in: .whitespaces).uppercased()
        if !text.hasPrefix("#") { text = "#" + text }
        if Color(hex: text) != nil {
            hex = text
            load()
        } else {
            draft = hex
        }
    }
}

extension ColorSwatches {
    static let widget: [Swatch] = ["red", "yellow", "green", "blue", "orange", "purple"]
        .map { Swatch(value: $0, title: Palette.title($0)) }

    /// Badge colours. Each passes 4.5:1 with its text in both themes. Purple
    /// fails in Light, so gray takes its place. Red, orange, green and blue
    /// are the badge-tuned role colours.
    static let badges: [Swatch] = {
        let order = ["danger", "yellow", "success", "info", "warning", "indigo"]
        let titles = ["danger": String(localized: "Red"), "warning": String(localized: "Orange"), "success": String(localized: "Green"), "info": String(localized: "Blue")]
        return order.map { name in
            Swatch(value: name, title: titles[name].map { String(localized: String.LocalizationValue($0)) } ?? Palette.title(name))
        }
    }()

    static let tileStyles: [Style] = [
        Style(value: "auto", title: String(localized: "Auto")),
        Style(value: "dark", title: String(localized: "Dark")),
        Style(value: "light", title: String(localized: "White")),
        Style(value: "clear", title: String(localized: "Clear")),
    ]
}

struct WallpaperSwatches: View {
    @Binding var selection: String
    @Environment(\.colorScheme) private var colorScheme

    private static func swatches(_ list: [(String, String)]) -> [ColorSwatches.Swatch] {
        list.map { ColorSwatches.Swatch(value: $0.0, title: $0.1, color: Color(hex: $0.0) ?? .black) }
    }

    private var list: [ColorSwatches.Swatch] {
        if colorScheme == .dark {
            return Self.swatches([("#000000", String(localized: "Black")), ("#0B1A2E", String(localized: "Midnight")), ("#0A2E33", String(localized: "Deep Teal")), ("#0F2A1C", String(localized: "Forest")), ("#241433", String(localized: "Plum")), ("#2A1C14", String(localized: "Espresso"))])
        }
        return Self.swatches([("#FFFFFF", String(localized: "White")), ("#E3ECF5", String(localized: "Mist")), ("#E0F2EA", String(localized: "Mint")), ("#F3ECDD", String(localized: "Sand")), ("#ECE6F7", String(localized: "Lavender")), ("#F7E6E8", String(localized: "Blush"))])
    }

    var body: some View {
        ColorSwatches(selection: $selection, swatches: list)
    }
}
