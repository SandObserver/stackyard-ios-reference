import SwiftUI

/// Where a field's server options come from.
struct OptionsSource {
    let widgetType: String
    let itemId: String?
    let row: (key: String, index: Int)?
    /// The whole form's values, transient ones included, as the server expects.
    let draft: () -> [String: JSONValue]
}

/// The sections of a widget's settings, built from its manifest.
struct WidgetFormSections: View {
    let manifest: WidgetManifest
    @Binding var values: [String: JSONValue]
    let size: String
    let itemId: String?

    var body: some View {
        let source = OptionsSource(widgetType: manifest.name, itemId: itemId, row: nil) { [values, manifest, size] in
            WidgetForm.collect(manifest.fields, values, size: size, includeTransient: true)
        }
        FieldSections(fields: manifest.fields, values: $values, size: size, source: source)
            .onAppear(perform: seedGroups)
            .onChange(of: size) { seedGroups() }
    }

    private func seedGroups() {
        for f in manifest.fields where f.type == "group" {
            let seeded = WidgetForm.seededRows(f, values[f.key], size: size)
            if values[f.key]?.arrayValue != seeded { values[f.key] = .array(seeded) }
        }
    }
}

/// Consecutive plain fields share one section, and their tips form its footer.
/// Groups, objects and pick lists get sections of their own.
private struct FieldSections: View {
    let fields: [WidgetField]
    @Binding var values: [String: JSONValue]
    let size: String
    let source: OptionsSource

    private enum Chunk: Identifiable {
        case plain(id: Int, fields: [WidgetField])
        case own(id: Int, field: WidgetField)

        var id: Int {
            switch self {
            case .plain(let id, _), .own(let id, _): id
            }
        }
    }

    private var chunks: [Chunk] {
        let shown = WidgetForm.visible(fields, values)
        var out: [Chunk] = []
        var run: [WidgetField] = []
        var runStart = 0
        for (i, f) in fields.enumerated() where shown[i] && f.searches == nil {
            if f.isSection {
                if !run.isEmpty { out.append(.plain(id: runStart * 2, fields: run)) }
                run = []
                out.append(.own(id: i * 2 + 1, field: f))
            } else {
                if run.isEmpty { runStart = i }
                run.append(f)
            }
        }
        if !run.isEmpty { out.append(.plain(id: runStart * 2, fields: run)) }
        return out
    }

    var body: some View {
        ForEach(chunks) { chunk in
            switch chunk {
            case .plain(_, let list):
                Section {
                    RowControls(fields: list, all: fields, values: $values, source: source)
                } footer: {
                    TipFooter(tips: tips(list, values))
                }
            case .own(_, let f):
                switch f.type {
                case "object":
                    let inner = objectBinding(f.key)
                    let sub = visibleSimple(f.fields, inner.wrappedValue)
                    Section {
                        RowControls(fields: sub, all: WidgetForm.simple(f.fields), values: inner, source: source)
                    } header: {
                        Text(f.title)
                    } footer: {
                        TipFooter(tips: tips(sub, inner.wrappedValue) + [f.hint].compactMap { $0 })
                    }
                case "group":
                    GroupSections(field: f, values: $values, size: size, source: source)
                default:
                    PickListSection(field: f, values: $values, size: size, source: source)
                }
            }
        }
    }

    private func objectBinding(_ key: String) -> Binding<[String: JSONValue]> {
        Binding { values[key]?.objectValue ?? [:] } set: { values[key] = .object($0) }
    }
}

/// The visible plain fields of a group row or object.
private func visibleSimple(_ fields: [WidgetField]?, _ values: [String: JSONValue]) -> [WidgetField] {
    let list = WidgetForm.simple(fields)
    let shown = WidgetForm.visible(list, values)
    return list.enumerated().filter { shown[$0.offset] && $0.element.searches == nil }.map(\.element)
}

/// A field's own tip, and the tip of the option it has chosen.
private func tips(_ fields: [WidgetField], _ values: [String: JSONValue]) -> [String] {
    fields.flatMap { f -> [String] in
        let chosen = f.type == "select" ? f.options?.first { $0.key == f.effective(values)?.text }?.hint : nil
        return [f.hint, chosen].compactMap { $0 }
    }
}

private struct TipFooter: View {
    let tips: [String]

    var body: some View {
        if !tips.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(tips.enumerated()), id: \.offset) { _, tip in
                    Text(tip).foregroundStyle(Color.accessibleSecondary)
                }
            }
        }
    }
}

/// The controls of one section. `all` holds every field the section's
/// search fields may name.
private struct RowControls: View {
    let fields: [WidgetField]
    let all: [WidgetField]
    @Binding var values: [String: JSONValue]
    let source: OptionsSource

    var body: some View {
        let query = Dictionary(all.compactMap { f in f.searches.map { ($0, f) } }) { a, _ in a }
        ForEach(fields) { f in
            FieldControl(field: f, values: $values, source: source, query: query[f.key])
        }
    }
}

/// Repeated rows, such as shelves or slots. A fixed count has no Add or Remove.
/// The rows' tips show once, under the last section.
private struct GroupSections: View {
    let field: WidgetField
    @Binding var values: [String: JSONValue]
    let size: String
    let source: OptionsSource

    @State private var removing: Int?

    var body: some View {
        let rows = values[field.key]?.arrayValue ?? []
        let (lo, hi) = field.bounds(size: size)
        let fixed = lo == hi
        let canAdd = !fixed && rows.count < hi
        let rowTips = uniqueTips(rows) + [field.hint].compactMap { $0 }
        ForEach(rows.indices, id: \.self) { index in
            let row = rowBinding(index)
            Section {
                RowControls(
                    fields: visibleSimple(field.fields, row.wrappedValue),
                    all: WidgetForm.simple(field.fields),
                    values: row,
                    source: OptionsSource(widgetType: source.widgetType, itemId: source.itemId, row: (field.key, index), draft: source.draft)
                )
                if !fixed, rows.count > lo {
                    Button(String(localized: "Remove \(field.title) \(index + 1)"), role: .destructive) { removing = index }
                        .confirmationDialog(
                            String(localized: "Remove \(field.title) \(index + 1)?"),
                            isPresented: Binding { removing == index } set: { if !$0 { removing = nil } },
                            titleVisibility: .visible
                        ) {
                            Button("Remove", role: .destructive) { remove(index) }
                            Button("Cancel", role: .cancel) {}
                        }
                }
            } header: {
                Text("\(field.title) \(index + 1)")
            } footer: {
                if !canAdd, index == rows.count - 1 { TipFooter(tips: rowTips) }
            }
        }
        if canAdd {
            Section {
                Button {
                    var list = rows
                    let tracked = WidgetForm.simple(field.fields).contains { $0.type == "secret" }
                    list.append(.object(tracked ? ["savedRow": .null] : [:]))
                    values[field.key] = .array(list)
                } label: {
                    Label("Add \(field.title)", image: "sy-plus")
                }
            } footer: {
                TipFooter(tips: rowTips)
            }
        }
    }

    /// Each tip once, in first-seen order, across every row.
    private func uniqueTips(_ rows: [JSONValue]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for row in rows {
            let values = row.objectValue ?? [:]
            for tip in tips(visibleSimple(field.fields, values), values) where seen.insert(tip).inserted {
                out.append(tip)
            }
        }
        return out
    }

    private func rowBinding(_ index: Int) -> Binding<[String: JSONValue]> {
        Binding {
            values[field.key]?.arrayValue?[safe: index]?.objectValue ?? [:]
        } set: { row in
            var list = values[field.key]?.arrayValue ?? []
            guard list.indices.contains(index) else { return }
            list[index] = .object(row)
            values[field.key] = .array(list)
        }
    }

    private func remove(_ index: Int) {
        var list = values[field.key]?.arrayValue ?? []
        guard list.indices.contains(index) else { return }
        list.remove(at: index)
        values[field.key] = .array(list)
    }
}

/// A fixed number of slots, each picking one of the server's options.
private struct PickListSection: View {
    let field: WidgetField
    @Binding var values: [String: JSONValue]
    let size: String
    let source: OptionsSource
    @Environment(ConfigStore.self) private var store
    @State private var options: [WidgetField.Option] = []
    @State private var problem: String?

    var body: some View {
        let count = field.pickCount(size: size)
        Section {
            ForEach(0..<count, id: \.self) { slot in
                Picker("\(field.rowLabel ?? field.title) \(slot + 1)", selection: slotBinding(slot)) {
                    Text("Not Set").tag("")
                    ForEach(choices(slot)) { option in
                        Text(option.title).tag(option.key)
                    }
                }
                .tint(Color.accessibleSecondary)
            }
        } header: {
            Text(field.title)
        } footer: {
            if let problem { Text(problem).foregroundStyle(Color.accessibleSecondary) } else if let hint = field.hint { Text(hint).foregroundStyle(Color.accessibleSecondary) }
        }
        .task { await load() }
    }

    private struct Choice: Identifiable {
        let key: String
        let title: String
        var id: String { key }
    }

    private func choices(_ slot: Int) -> [Choice] {
        var list = (field.options ?? options).map { Choice(key: $0.key, title: $0.title) }
        let current = slotBinding(slot).wrappedValue
        if !current.isEmpty, !list.contains(where: { $0.key == current }) { list.insert(.init(key: current, title: current), at: 0) }
        return list
    }

    private func slotBinding(_ slot: Int) -> Binding<String> {
        Binding {
            let list = values[field.key]?.arrayValue ?? []
            guard let v = list[safe: slot], v != .null else { return "" }
            return v.text
        } set: { chosen in
            var list = values[field.key]?.arrayValue ?? []
            while list.count <= slot { list.append(.null) }
            list[slot] = chosen.isEmpty ? .null : .string(chosen)
            values[field.key] = .array(list)
        }
    }

    private func load() async {
        guard let endpoint = field.optionsFrom, let client = store.client else { return }
        do throws(ServerError) {
            options = try await client.widgetOptions(widgetId: source.itemId, widgetType: source.widgetType, endpoint: endpoint, config: source.draft(), row: source.row)
            problem = options.isEmpty ? String(localized: "Nothing found.") : nil
        } catch {
            problem = error.message
        }
    }
}

/// One plain field as a native control.
private struct FieldControl: View {
    let field: WidgetField
    @Binding var values: [String: JSONValue]
    let source: OptionsSource
    let query: WidgetField?

    var body: some View {
        switch field.type {
        case "secret":
            FieldRow(
                title: field.title,
                text: string,
                prompt: values[field.key + "Set"]?.boolValue == true ? String(localized: "Configured") : String(localized: "Not Set"),
                secure: true
            )
        case "number" where field.key == "dupPollSec":
            IntervalPicker(
                title: field.title.replacingOccurrences(of: " (sec)", with: ""),
                seconds: Binding {
                    field.effective(values)?.doubleValue.map { Int($0) }
                } set: { values[field.key] = $0.map { .number(Double($0)) } },
                presets: [30, 60, 300, 900, 3600],
                range: 10...86_400,
                fallback: 60
            )
        case "number":
            FieldRow(title: field.title, text: string, prompt: field.placeholder ?? (field.isOptional ? String(localized: "Optional") : String(localized: "Required")))
                .keyboardType(.decimalPad)
        case "toggle":
            Toggle(field.title, isOn: Binding {
                field.effective(values)?.boolValue ?? false
            } set: { values[field.key] = .bool($0) })
        case "color":
            VStack(alignment: .leading, spacing: 6) {
                Text(field.title)
                ColorSwatches(
                    selection: Binding { field.effective(values)?.text ?? "#0091FF" } set: { values[field.key] = .string($0) },
                    swatches: ColorSwatches.widget
                )
            }
        case "multiselect":
            NavigationLink {
                MultiSelectScreen(field: field, values: $values)
            } label: {
                let chosen = field.effective(values)?.arrayValue?.map(\.text) ?? []
                let titles = (field.options ?? []).filter { chosen.contains($0.key) }.map(\.title)
                ValueRow(field.title, value: titles.isEmpty ? String(localized: "None") : titles.formatted(.list(type: .and)))
            }
        case "select" where field.optionsFrom != nil:
            NavigationLink {
                OptionsScreen(field: field, values: $values, source: source, query: query)
            } label: {
                ValueRow(field.title, value: selectedTitle)
            }
        case "select":
            if segmented {
                StackedRow(title: Text(field.title)) {
                    picker.pickerStyle(.segmented)
                }
            } else {
                picker.pickerStyle(.menu)
            }
        default:
            let isURL = field.key.lowercased().contains("url")
            let isName = ["label", "name", "title"].contains { field.key.lowercased().contains($0) }
            FieldRow(title: field.title, text: string, prompt: field.placeholder ?? (field.isOptional ? String(localized: "Optional") : String(localized: "Required")))
                .keyboardType(isURL ? .URL : .default)
                .textInputAutocapitalization(isName ? .sentences : .never)
                .autocorrectionDisabled(!isName)
        }
    }

    /// Only switches between a few fixed views or units are segmented.
    /// Providers, faces and other lists that can grow use a menu.
    private static let segmentedKeys: Set<String> = ["units", "view", "githubView", "openIn"]

    private var segmented: Bool {
        let opts = field.options ?? []
        return field.isPills && Self.segmentedKeys.contains(field.key) && opts.count <= 3 && opts.allSatisfy { $0.title.count <= 14 }
    }

    private var picker: some View {
        Picker(field.title, selection: Binding {
            field.effective(values)?.text ?? ""
        } set: { chosen in
            values[field.key] = (field.options ?? []).first { $0.key == chosen }?.value ?? .string(chosen)
        }) {
            if !field.isPills, (field.effective(values)?.text ?? "").isEmpty, !(field.options ?? []).contains(where: { $0.key.isEmpty }) {
                Text("Not Set").tag("")
            }
            ForEach(field.options ?? [], id: \.key) { option in
                Text(option.title).tag(option.key)
            }
        }
        .tint(Color.accessibleSecondary)
    }

    private var selectedTitle: String {
        let current = field.effective(values)?.text ?? ""
        if current.isEmpty { return String(localized: "Not Set") }
        return (field.options ?? []).first { $0.key == current }?.title ?? current
    }

    private var string: Binding<String> {
        Binding {
            values[field.key]?.text ?? (field.type == "secret" ? "" : field.default?.text ?? "")
        } set: { values[field.key] = .string($0) }
    }
}

private struct MultiSelectScreen: View {
    let field: WidgetField
    @Binding var values: [String: JSONValue]

    var body: some View {
        let chosen = Set(field.effective(values)?.arrayValue?.map(\.text) ?? [])
        List(field.options ?? [], id: \.key) { option in
            let on = chosen.contains(option.key)
            Button {
                var next = chosen
                if on { next.remove(option.key) } else { next.insert(option.key) }
                values[field.key] = .array((field.options ?? []).map(\.key).filter(next.contains).map(JSONValue.string))
            } label: {
                HStack {
                    Text(option.title).foregroundStyle(.primary)
                    Spacer()
                    if on {
                        StackyardIcon("check", size: 17).foregroundStyle(.tint)
                    }
                }
            }
            .accessibilityAddTraits(on ? .isSelected : [])
        }
        .navigationTitle(field.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Options the widget's server code lists. A field that names a search field
/// gets a search bar, and its text is sent as that field.
private struct OptionsScreen: View {
    let field: WidgetField
    @Binding var values: [String: JSONValue]
    let source: OptionsSource
    let query: WidgetField?
    @Environment(ConfigStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var options: [WidgetField.Option] = []
    @State private var loading = false
    @State private var problem: String?
    @State private var text = ""

    var body: some View {
        let current = field.effective(values)?.text ?? ""
        List {
            if field.isOptional || current.isEmpty {
                row(key: "", title: String(localized: "Not Set"), hint: nil, current: current) { values[field.key] = .string("") }
            }
            ForEach(options, id: \.key) { option in
                row(key: option.key, title: option.title, hint: option.hint, current: current) {
                    values[field.key] = option.value
                    for key in field.carries ?? [] where option.set?[key] != nil { values[key] = option.set?[key] }
                }
            }
        }
        .overlay {
            if !store.isServer {
                ContentUnavailableView("Needs a Server", image: "sy-err-offline", description: Text("Connect to Stackyard to load these options."))
            } else if let problem {
                ContentUnavailableView { Label { Text("Not Loaded") } icon: { MotionGlyph("sy-warning") } } description: { Text(problem) }
            } else if loading, options.isEmpty {
                ProgressView()
            } else if options.isEmpty, query != nil, !text.isEmpty {
                ContentUnavailableView.search(text: text).modifier(SearchWiggle())
            }
        }
        .navigationTitle(field.title)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(SearchIf(query: query, text: $text))
        .task(id: text) { await load() }
    }

    private func row(key: String, title: String, hint: String?, current: String, choose: @escaping () -> Void) -> some View {
        Button {
            choose()
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(title).foregroundStyle(.primary)
                    if let hint { Text(hint).font(.subheadline).foregroundStyle(Color.accessibleSecondary) }
                }
                Spacer()
                if key == current {
                    StackyardIcon("check", size: 17).foregroundStyle(.tint)
                }
            }
        }
        .accessibilityAddTraits(key == current ? .isSelected : [])
    }

    private func load() async {
        guard let endpoint = field.optionsFrom, let client = store.client else { return }
        if let query {
            values[query.key] = .string(text)
            guard !text.trimmingCharacters(in: .whitespaces).isEmpty else {
                options = []
                return
            }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
        }
        loading = true
        problem = nil
        defer { loading = false }
        do throws(ServerError) {
            let found = try await client.widgetOptions(widgetId: source.itemId, widgetType: source.widgetType, endpoint: endpoint, config: source.draft(), row: source.row)
            guard !Task.isCancelled else { return }
            options = found
        } catch {
            guard !Task.isCancelled else { return }
            problem = error.message
        }
    }
}

private struct SearchIf: ViewModifier {
    let query: WidgetField?
    @Binding var text: String

    func body(content: Content) -> some View {
        if let query {
            content.searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: query.placeholder ?? String(localized: "Search"))
        } else {
            content
        }
    }
}
