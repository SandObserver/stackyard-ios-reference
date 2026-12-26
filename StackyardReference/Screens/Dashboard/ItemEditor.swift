import SwiftUI

/// Add and edit form for apps, widgets and folders, shown as a sheet with
/// Cancel and Save.
struct ItemEditor: View {
    let target: EditorTarget
    @Environment(ConfigStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Item
    @State private var original: Item
    @State private var confirmDiscard = false
    @State private var confirmDelete = false

    private static let proxmoxGuests = ["100", "101", "102"]

    init(target: EditorTarget) {
        self.target = target
        let start: Item
        switch target {
        case .new(let kind, _): start = .new(kind)
        case .edit(let item): start = item
        }
        draft = start
        original = start
    }

    private var isNew: Bool {
        if case .new = target { true } else { false }
    }

    private var hasChanges: Bool { draft != original }

    private var kindTitle: String {
        switch draft.kind {
        case .app: "App"
        case .widget: "Widget"
        case .folder: "Folder"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                switch draft.kind {
                case .app: appFields
                case .widget: widgetFields
                case .folder: folderFields
                }
                if !isNew, !draft.isSystem {
                    Section {
                        Button("Delete \(kindTitle)", role: .destructive) { confirmDelete = true }
                            .foregroundStyle(Color.accessibleRed)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle(isNew ? "Add \(kindTitle)" : "Edit \(kindTitle)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) {
                        if hasChanges { confirmDiscard = true } else { dismiss() }
                    }
                    .confirmationDialog("Discard Changes?", isPresented: $confirmDiscard) {
                        Button("Discard Changes", role: .destructive) { dismiss() }
                        Button("Keep Editing", role: .cancel) {}
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", role: .confirm) { save() }
                        .disabled(draft.label.trimmingCharacters(in: .whitespaces).isEmpty || (!isNew && !hasChanges))
                }
            }
            .alert("Delete \"\(draft.label)\"?", isPresented: $confirmDelete) {
                Button("Delete", role: .destructive) {
                    store.config.delete(draft.id)
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                if draft.kind == .folder {
                    Text("The apps inside stay on the dashboard.")
                }
            }
        }
        .interactiveDismissDisabled(hasChanges)
    }

    // MARK: Apps

    @ViewBuilder private var appFields: some View {
        Section {
            FieldRow(title: "Name", text: $draft.label, prompt: "My App")
            if !draft.isSystem {
                FieldRow(title: "URL", text: optional($draft.href), prompt: "https://app.example.com")
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                FieldRow(title: "Icon", text: optional($draft.iconUrl), prompt: "Name or full URL")
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        }

        if !draft.isSystem {
            Section(titled: "Color") {
                Picker("Tile", selection: tileColor) {
                    Text("Auto").tag("auto")
                    Text("Dark").tag("dark")
                    Text("Light").tag("light")
                    Text("Custom").tag("custom")
                }
                .tint(Color.accessibleSecondary)
                if tileColor.wrappedValue == "custom" {
                    ColorPicker("Custom Color", selection: customColor, supportsOpacity: false)
                }
            }

            Section {
                Toggle("Health Check", isOn: $draft.healthCheckEnabled)
                .tint(Color.success)
                if draft.healthCheckEnabled {
                    Picker("Type", selection: $draft.healthCheckKind) {
                        Text("Container").tag(HealthCheckKind.container)
                        Text("Ping").tag(HealthCheckKind.ping)
                        Text("Proxmox").tag(HealthCheckKind.proxmox)
                    }
                    .pickerStyle(.segmented)
                    healthCheckTargetField
                }
            } footer: {
                Group {
                    if !store.config.settings.healthChecks {
                        Text("Health checks are off in General.")
                    }
                }
                .foregroundStyle(Color.accessibleSecondary)
            }

            Section {
                Toggle("Live Activity", isOn: $draft.liveActivity)
                .tint(Color.success)
            }
        }

        Section {
            Toggle("Show in Dock", isOn: $draft.isDocked)
            .tint(Color.success)
                .disabled(dockIsFull)
        } footer: {
            Group {
                if dockIsFull {
                    Text("Dock full (\(StackyardConfig.dockMax)/\(StackyardConfig.dockMax)). Remove an app first.")
                }
            }
            .foregroundStyle(Color.accessibleSecondary)
            }
    }

    @ViewBuilder private var healthCheckTargetField: some View {
        switch draft.healthCheckKind {
        case .container:
            FieldRow(title: "Container", text: $draft.healthCheckTarget, prompt: "container-name")
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        case .ping:
            FieldRow(title: "Ping URL", text: $draft.healthCheckTarget, prompt: "http://your-server-ip:port")
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        case .proxmox:
            Picker("Guest", selection: $draft.healthCheckTarget) {
                Text("Choose a guest").tag("")
                ForEach(Self.proxmoxGuests, id: \.self) { guest in
                    Text("Guest \(guest)").tag(guest)
                }
            }
            .tint(Color.accessibleSecondary)
        }
    }

    private var dockIsFull: Bool {
        !original.isDocked && !draft.isDocked && store.config.dockItems.count >= StackyardConfig.dockMax
    }

    private var tileColor: Binding<String> {
        Binding {
            switch draft.color {
            case nil: "auto"
            case "dark": "dark"
            case "light": "light"
            default: "custom"
            }
        } set: { choice in
            switch choice {
            case "auto": draft.color = nil
            case "dark", "light": draft.color = choice
            default: draft.color = draft.color.flatMap { Color(hex: $0) } != nil ? draft.color : "#2167BC"
            }
        }
    }

    private var customColor: Binding<Color> {
        Binding {
            draft.color.flatMap { Color(hex: $0) } ?? .blue
        } set: {
            draft.color = $0.hexString
        }
    }

    // MARK: Widgets and folders

    @ViewBuilder private var widgetFields: some View {
        Section {
            FieldRow(title: "Name", text: $draft.label, prompt: "Widget")
            ValueRow("Type", value: ItemIcon.widgetTitle(draft.widgetType))
            Picker("Size", selection: $draft.widgetSize) {
                Text("Small").tag(WidgetSize.small)
                Text("Medium").tag(WidgetSize.medium)
                Text("Large").tag(WidgetSize.large)
                Text("Extra Large").tag(WidgetSize.xlarge)
            }
            .tint(Color.accessibleSecondary)
        }
    }

    @ViewBuilder private var folderFields: some View {
        Section {
            FieldRow(title: "Folder Name", text: $draft.label, prompt: "Media")
        } footer: {
            Group {
                if !isNew {
                    let count = draft.children.count
                    Text(count == 1 ? "1 app" : "\(count) apps")
                }
            }
            .foregroundStyle(Color.accessibleSecondary)
            }
    }

    // MARK: Actions

    private func save() {
        var item = draft
        item.label = item.label.trimmingCharacters(in: .whitespaces)
        if case .new(_, let folderID) = target {
            store.config.save(item, inFolder: folderID)
        } else {
            store.config.save(item)
        }
        dismiss()
    }

    private func optional(_ binding: Binding<String?>) -> Binding<String> {
        Binding { binding.wrappedValue ?? "" } set: { binding.wrappedValue = $0 }
    }
}
