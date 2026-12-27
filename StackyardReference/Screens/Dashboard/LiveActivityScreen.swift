import SwiftUI

/// The Live Activity settings of one app: the API to read, how to sign in to
/// it, and which numbers its badge shows.
struct LiveActivityScreen: View {
    @Binding var activity: LiveActivity
    let itemId: String?
    let skipTls: Bool
    @Environment(ConfigStore.self) private var store
    @State private var found: [ServerClient.FoundNumber] = []
    @State private var fetching = false
    @State private var status: (ok: Bool, text: String)?

    var body: some View {
        Form {
            Section {
                Toggle("Live Activity", isOn: $activity.enabled.animation())
            } footer: {
                Text("Shows a number from the app's own API as a badge on its tile.").foregroundStyle(Color.accessibleSecondary)
            }

            if activity.enabled {
                Section {
                    TextField("API URL", text: $activity.url, prompt: Text(verbatim: "http://container-name:port/api/v2"))
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("API URL")
                } footer: {
                    if activity.urlHasLogin {
                        Label("Enter the username and password under Authentication. A login in the URL is not sent.", systemImage: "exclamationmark.triangle").foregroundStyle(Color.accessibleSecondary)
                    }
                }

                Section {
                    Button {
                        Task { await fetch() }
                    } label: {
                        LabeledContent("Fetch Values") {
                            if fetching { ProgressView() }
                        }
                    }
                    .disabled(fetching || activity.url.trimmingCharacters(in: .whitespaces).isEmpty)
                } footer: {
                    if let status {
                        Label(status.text, systemImage: status.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(status.ok ? Color.success : Color.accessibleRed)
                    }
                }

                authentication

                labelsSection

                if activity.labels.count >= 2 {
                    Section {
                        Toggle("Show as a Single Badge", isOn: $activity.combine)
                    } footer: {
                        Text("Every label's value is added together and shown as one number. Turn this off to show one label at a time, starting with the highest in the list that has something to report.").foregroundStyle(Color.accessibleSecondary)
                    }
                }

                Section {
                    IntervalPicker(
                        title: String(localized: "Update Every"),
                        seconds: Binding { activity.pollSeconds ?? 30 } set: { activity.interval = String($0 ?? 30) },
                        presets: Self.pollPresets,
                        range: LiveActivity.pollMin...LiveActivity.pollMax,
                        fallback: 30
                    )
                } footer: {
                    Text("How often Stackyard asks the app's API for a new number.").foregroundStyle(Color.accessibleSecondary)
                }
            }
        }
        .navigationTitle("Live Activity")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if activity.enabled, hasDeletableRows { EditButton() }
        }
        .onChange(of: status?.text) { _, text in
            if let text { announce(text) }
        }
    }

    private var hasDeletableRows: Bool {
        !activity.labels.isEmpty || (activity.authOn && !(activity.params.isEmpty && activity.headers.isEmpty))
    }

    private func labelMove(_ id: LiveActivity.Label.ID) -> RowMove {
        guard let index = activity.labels.firstIndex(where: { $0.id == id }) else { return RowMove() }
        var move = RowMove()
        if index > 0 {
            move.up = { activity.labels.move(fromOffsets: [index], toOffset: index - 1) }
        }
        if index < activity.labels.count - 1 {
            move.down = { activity.labels.move(fromOffsets: [index], toOffset: index + 2) }
        }
        return move
    }

    private var labelsSection: some View {
        Section {
            ForEach($activity.labels) { $label in
                NavigationLink {
                    ActivityLabelScreen(label: $label, choices: choices(for: label))
                } label: {
                    ActivityLabelRow(
                        title: label.name.isEmpty ? title(of: label.path) : label.name,
                        value: found.first(where: { $0.path == label.path })?.value
                    )
                }
                .rowEditing(move: labelMove(label.id)) { activity.labels.removeAll { $0.id == label.id } }
            }
            .onDelete { activity.labels.remove(atOffsets: $0) }
            .onMove { activity.labels.move(fromOffsets: $0, toOffset: $1) }
            Button {
                addLabel()
            } label: {
                Label("Add Label", systemImage: "plus")
            }
            .disabled(nextPath == nil || activity.labels.count >= LiveActivity.maxLabels)
        } header: {
            Text("Labels")
        } footer: {
            if activity.labels.count >= LiveActivity.maxLabels {
                Text("A badge shows at most \(LiveActivity.maxLabels) labels.").foregroundStyle(Color.accessibleSecondary)
            } else if found.isEmpty, activity.labels.isEmpty {
                Text("Fetch values first, then add a label for each number to show.").foregroundStyle(Color.accessibleSecondary)
            } else {
                Text("The badge shows the first label in this list that reaches its threshold.").foregroundStyle(Color.accessibleSecondary)
            }
        }
    }

    @ViewBuilder private var authentication: some View {
        Section {
            Toggle("Authentication", isOn: $activity.authOn.animation())
            if activity.authOn {
                FieldRow(title: String(localized: "Username"), text: $activity.username)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                FieldRow(
                    title: String(localized: "Password"),
                    text: $activity.password,
                    prompt: activity.passwordSet ? String(localized: "Configured") : String(localized: "Not Set"),
                    secure: true
                )
            }
        } footer: {
            if activity.authOn {
                Text("Leave Password blank to keep the stored one.").foregroundStyle(Color.accessibleSecondary)
            }
        }
        if activity.authOn {
            KeyValueSection(title: "Query Parameters", addTitle: "Add Parameter", rows: $activity.params)
            KeyValueSection(title: "Headers", addTitle: "Add Header", rows: $activity.headers)
        }
    }

    private static let pollPresets = [30, 60, 300, 900, 3600]

    private var nextPath: String? {
        let used = Set(activity.labels.map(\.path))
        return found.first { !used.contains($0.path) }?.path
    }

    private func addLabel() {
        guard let path = nextPath else { return }
        activity.labels.append(LiveActivity.Label(path: path))
    }

    private func title(of path: String) -> String {
        found.first { $0.path == path }?.label ?? path
    }

    /// The fetched values free for this label, plus its own.
    private func choices(for label: LiveActivity.Label) -> [ActivityLabelScreen.Choice] {
        let taken = Set(activity.labels.map(\.path)).subtracting([label.path])
        var out = found.filter { !taken.contains($0.path) }.map {
            ActivityLabelScreen.Choice(path: $0.path, title: $0.label ?? $0.path, value: $0.value)
        }
        if !out.contains(where: { $0.path == label.path }) {
            out.insert(.init(path: label.path, title: label.path, value: nil), at: 0)
        }
        return out
    }

    private func fetch() async {
        let url = activity.url.trimmingCharacters(in: .whitespaces)
        guard let client = store.client else {
            found = [.init(path: "queue.$count", value: 3, label: "queue (count)", computed: true)]
            status = (true, String(localized: "Found 1 value"))
            return
        }
        fetching = true
        status = nil
        defer { fetching = false }
        let auth = activity.auth
        do throws(ServerError) {
            found = try await client.fetchActivity(url: url, params: auth.params, headers: auth.headers, login: auth.login, skipTls: skipTls, itemId: itemId)
            if found.isEmpty {
                let bare = URL(string: url).map { $0.path.isEmpty || $0.path == "/" } ?? false
                status = (!bare, bare
                    ? String(localized: "Connected, but this is the app's web page. Add the path of its API, such as /api.")
                    : String(localized: "Connected, no numeric values found"))
            } else {
                status = (true, String(localized: "Found \(found.count) values"))
                if activity.labels.isEmpty { addLabel() }
            }
        } catch {
            status = (false, error.message)
            if case .server(let code, _) = error, code == 401 || code == 403 { activity.authOn = true }
        }
    }
}

private struct ActivityLabelRow: View {
    let title: String
    let value: Double?

    var body: some View {
        LabeledContent(title) {
            if let value {
                Text(value, format: .number)
                    .foregroundStyle(Color.accessibleSecondary)
            }
        }
    }
}

/// Query parameters or headers: key, value and whether the value is a stored secret.
private struct KeyValueSection: View {
    let title: LocalizedStringKey
    let addTitle: LocalizedStringKey
    @Binding var rows: [LiveActivity.Row]

    var body: some View {
        Section {
            ForEach($rows) { $row in
                NavigationLink {
                    KeyValueScreen(row: $row)
                } label: {
                    LabeledContent(row.key.isEmpty ? String(localized: "New") : row.key) {
                        Text(row.secret ? (row.value.isEmpty && row.valueSet ? String(localized: "Configured") : "••••") : row.value)
                            .foregroundStyle(Color.accessibleSecondary)
                    }
                }
                .rowEditing(move: nil) { rows.removeAll { $0.id == row.id } }
            }
            .onDelete { rows.remove(atOffsets: $0) }
            Button {
                rows.append(LiveActivity.Row())
            } label: {
                Label(addTitle, systemImage: "plus")
            }
        } header: {
            Text(title)
        }
    }
}

private struct KeyValueScreen: View {
    @Binding var row: LiveActivity.Row

    var body: some View {
        Form {
            Section {
                FieldRow(title: String(localized: "Key"), text: $row.key)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                FieldRow(
                    title: String(localized: "Value"),
                    text: $row.value,
                    prompt: row.valueSet ? String(localized: "Configured") : "",
                    secure: row.secret
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                Toggle("Secret", isOn: $row.secret)
                    .onChange(of: row.secret) { _, on in if !on { row.valueSet = false } }
            } footer: {
                Text("Store this value as a credential: hidden after saving and never exported. Turning Secret off clears the stored value.").foregroundStyle(Color.accessibleSecondary)
            }
        }
        .navigationTitle(row.key.isEmpty ? String(localized: "New") : row.key)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// One badge label: which value it shows, its name, unit, colour and threshold.
struct ActivityLabelScreen: View {
    struct Choice: Hashable {
        let path: String
        let title: String
        let value: Double?
    }

    @Binding var label: LiveActivity.Label
    let choices: [Choice]

    var body: some View {
        Form {
            Section {
                Picker("Value", selection: $label.path) {
                    ForEach(choices, id: \.path) { choice in
                        if let value = choice.value {
                            Text("\(choice.title), \(value.formatted())").tag(choice.path)
                        } else {
                            Text(choice.title).tag(choice.path)
                        }
                    }
                }
                .pickerStyle(.navigationLink)
                FieldRow(title: String(localized: "Name"), text: $label.name, prompt: String(localized: "Optional"))
                FieldRow(title: String(localized: "Unit"), text: $label.unit, prompt: String(localized: "e.g. GB"))
                LabeledContent("Show From") {
                    HStack(spacing: 12) {
                        TextField("Show From", text: $label.min, prompt: Text("e.g. 5"))
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                        Stepper("Show From", value: Binding {
                            Int(label.min) ?? 0
                        } set: { label.min = $0 > 0 ? String($0) : "" }, in: 0...Int.max)
                        .labelsHidden()
                    }
                }
            } footer: {
                Text("Show From hides the badge until the value reaches this number.").foregroundStyle(Color.accessibleSecondary)
            }
            Section("Color") {
                ColorSwatches(selection: $label.color, swatches: ColorSwatches.badges)
            }
        }
        .navigationTitle(label.name.isEmpty ? String(localized: "Label") : label.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// A short label of the owner's choice, always shown on the tile.
struct FixedLabelScreen: View {
    @Binding var item: Item

    var body: some View {
        Form {
            Section {
                Toggle("Fixed Label", isOn: $item.fixedLabelOn.animation())
            } footer: {
                Text("Shows a short label on the tile, such as Backup or Beta.").foregroundStyle(Color.accessibleSecondary)
            }
            if item.fixedLabelOn {
                Section {
                    FieldRow(title: String(localized: "Label Text"), text: $item.fixedLabelText, prompt: String(localized: "e.g. Backup"))
                } footer: {
                    Text("Up to \(Item.fixedLabelMax) characters.").foregroundStyle(Color.accessibleSecondary)
                }
                Section("Color") {
                    ColorSwatches(selection: $item.fixedLabelColor, swatches: ColorSwatches.badges)
                }
            }
        }
        .navigationTitle("Fixed Label")
        .navigationBarTitleDisplayMode(.inline)
    }
}
