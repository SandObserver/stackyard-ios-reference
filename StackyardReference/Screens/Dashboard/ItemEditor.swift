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
    @State private var activity: LiveActivity
    @State private var guests: [ServerClient.Guest] = []
    @State private var guestProblem: String?
    @State private var variants: [ServerClient.IconHit.Variant] = []
    @State private var problem: String?
    @State private var registry: [WidgetManifest]?
    @State private var choosingIcon = false
    @State private var widgetValues: [String: JSONValue]

    private static let referrerPolicies = [
        "no-referrer", "no-referrer-when-downgrade", "origin", "origin-when-cross-origin",
        "same-origin", "strict-origin", "strict-origin-when-cross-origin", "unsafe-url",
    ]

    private static let demoGuests = [100, 101, 102].map { ServerClient.Guest(vmid: $0, name: nil, type: nil, node: nil) }

    init(target: EditorTarget) {
        self.target = target
        let start: Item
        switch target {
        case .new(let kind, _):
            var item = Item.new(kind)
            if kind == .widget { item.widgetType = "custom" }
            start = item
        case .edit(let item): start = item
        }
        draft = start
        _widgetValues = State(initialValue: start.widgetConfig)
        original = start
        _activity = State(initialValue: LiveActivity(start))
    }

    private var isNew: Bool {
        if case .new = target { true } else { false }
    }

    private var hasChanges: Bool {
        draft != original || activity != LiveActivity(original) || (draft.kind == .widget && widgetValues != original.widgetConfig)
    }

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
                        .disabled((!draft.isSystem && draft.label.trimmingCharacters(in: .whitespaces).isEmpty) || (!isNew && !hasChanges))
                }
            }
            .alert(
                "Can't Save",
                isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } },
                presenting: problem
            ) { _ in
                Button("OK") {}
            } message: { text in
                Text(text)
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
        if draft.isSystem {
            Section {
                Toggle("Show Settings on Dashboard", isOn: Binding { !draft.hidden } set: { shown in
                    draft.hidden = !shown
                    if !shown { draft.isDocked = false }
                })
            } footer: {
                Text("When hidden, open Settings from search or by its address.")
            }
        } else {
            Section {
                FieldRow(title: "Name", text: $draft.label, prompt: "My App")
                    .onChange(of: draft.label) { _, new in
                        if new.count > Item.nameMax { draft.label = String(new.prefix(Item.nameMax)) }
                    }
                Button {
                    choosingIcon = true
                } label: {
                    HStack {
                        Text("Icon").foregroundStyle(.primary)
                        Spacer()
                        ItemIcon(item: draft)
                    }
                }
                .sheet(isPresented: $choosingIcon) {
                    IconPicker(iconUrl: $draft.iconUrl, label: draft.label)
                }
                if variants.count > 1 {
                    Picker("Variant", selection: optional($draft.iconUrl)) {
                        ForEach(variants, id: \.ref) { variant in
                            Text(variantTitle(variant.key)).tag(variant.ref)
                        }
                    }
                }
            }
            .task(id: draft.iconUrl) { await loadVariants() }

            URLFieldSection(
                title: "URL",
                text: optional($draft.href),
                prompt: "https://app.example.com",
                footer: hrefHasLogin ? "Anyone who can open the dashboard can read a username and password in this link. Remove them and sign in on the service's own page." : nil
            )

            Section {
                ColorSwatches(
                    selection: Binding { draft.color ?? "auto" } set: { draft.color = $0 == "auto" ? nil : $0 },
                    swatches: ColorSwatches.hues,
                    styles: ColorSwatches.tileStyles
                )
            } header: {
                Text("Tile Color")
            } footer: {
                Text("Auto follows Light and Dark mode.")
            }

            Section {
                Toggle("Health Check", isOn: $draft.healthCheckEnabled.animation())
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
                if !store.config.settings.healthChecks {
                    Text("Health checks are off in General.")
                } else if draft.healthCheckEnabled, draft.healthCheckKind == .proxmox, let guestProblem {
                    Text(guestProblem)
                }
            }
            .task(id: draft.healthCheckEnabled && draft.healthCheckKind == .proxmox) { await loadGuests() }

            if draft.healthCheckEnabled, draft.healthCheckKind == .ping {
                ConnectionTest { await testPing() }
            }

            Section {
                Toggle("Allow Self-Signed Certificate", isOn: $draft.skipTlsVerify)
            } footer: {
                Text("Turn on only for a service on your own network that uses its own certificate. Applies to Ping and Live Activity.")
            }

            Section {
                NavigationLink {
                    FixedLabelScreen(item: $draft)
                } label: {
                    ValueRow("Fixed Label", value: draft.fixedLabelOn ? String(localized: "On") : String(localized: "Off"))
                }
                NavigationLink {
                    LiveActivityScreen(activity: $activity, itemId: isNew ? nil : draft.id, skipTls: draft.skipTlsVerify)
                } label: {
                    ValueRow("Live Activity", value: activity.enabled ? String(localized: "On") : String(localized: "Off"))
                }
            } header: {
                Text("Badge")
            } footer: {
                Text("A badge on the tile shows a short label of your own, or a live number from the app's API.")
            }
        }

        Section {
            Toggle("Show in Dock", isOn: $draft.isDocked)
                .disabled(dockIsFull || draft.hidden)
        } footer: {
            if dockIsFull {
                Text("Dock full (\(StackyardConfig.dockMax)/\(StackyardConfig.dockMax)). Remove an app first.")
            }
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
            Picker("Guest", selection: $draft.proxmoxGuest) {
                Text("Choose a Guest").tag(0)
                ForEach(guestChoices) { guest in
                    Text(guest.name.map { "\($0) (\(guest.vmid))" } ?? "Guest \(guest.vmid)").tag(guest.vmid)
                }
            }
        }
    }

    /// The server's guests, plus a stored one it no longer lists.
    private var guestChoices: [ServerClient.Guest] {
        var list = store.isServer ? guests : Self.demoGuests
        let stored = draft.proxmoxGuest
        if stored > 0, !list.contains(where: { $0.vmid == stored }) {
            list.insert(.init(vmid: stored, name: nil, type: nil, node: nil), at: 0)
        }
        return list
    }

    private var dockIsFull: Bool {
        !original.isDocked && !draft.isDocked && store.config.dockItems.count >= StackyardConfig.dockMax
    }

    private var hrefHasLogin: Bool {
        guard let href = draft.href else { return false }
        return URLComponents(string: href)?.user != nil
    }

    private func variantTitle(_ key: String) -> String {
        switch key {
        case "light": String(localized: "Light")
        case "dark": String(localized: "Dark")
        default: String(localized: "Default")
        }
    }

    private func loadVariants() async {
        guard let client = store.client, let ref = draft.iconUrl, !ref.contains("://") else {
            variants = []
            return
        }
        let found = await client.iconVariants(ref)
        variants = found.contains(where: { $0.ref == draft.iconUrl }) ? found : []
    }

    private func loadGuests() async {
        guard draft.healthCheckEnabled, draft.healthCheckKind == .proxmox, let client = store.client else { return }
        guestProblem = nil
        do throws(ServerError) {
            guests = try await client.proxmoxGuests()
            if guests.isEmpty { guestProblem = String(localized: "No VMs or containers found.") }
        } catch {
            guestProblem = error.message
        }
    }

    private func testPing() async -> (ok: Bool, message: String) {
        let url = draft.healthCheckTarget.trimmingCharacters(in: .whitespaces)
        guard !url.isEmpty else { return (false, String(localized: "Enter a URL first.")) }
        guard let client = store.client else { return (true, String(localized: "Reachable")) }
        do throws(ServerError) {
            let r = try await client.ping(url, skipTls: draft.skipTlsVerify)
            if r.ok { return (true, r.status.map { String(localized: "Reachable (HTTP \($0))") } ?? String(localized: "Reachable")) }
            return (false, r.error ?? String(localized: "Not reachable"))
        } catch {
            return (false, error.message)
        }
    }

    // MARK: Widgets and folders

    private var manifest: WidgetManifest? {
        registry?.first { $0.name == draft.widgetType }
    }

    private var isCustomWidget: Bool { draft.widgetType == "custom" }

    private var sizeChoices: [WidgetSize] {
        if isCustomWidget { return WidgetSize.allCases }
        guard let manifest else { return [draft.widgetSize] }
        let list = manifest.sizes(for: widgetValues).compactMap(WidgetSize.init(rawValue:))
        return list.isEmpty ? [draft.widgetSize] : list
    }

    @ViewBuilder private var widgetFields: some View {
        Section {
            FieldRow(title: "Name", text: $draft.label, prompt: manifest?.label ?? String(localized: "My Widget"))
                .onChange(of: draft.label) { _, new in
                    if new.count > Item.nameMax { draft.label = String(new.prefix(Item.nameMax)) }
                }
            if let registry {
                Picker("Widget Type", selection: Binding { draft.widgetType ?? "custom" } set: { draft.widgetType = $0 }) {
                    ForEach(typeChoices(registry), id: \.0) { name, label in
                        Text(label).tag(name)
                    }
                }
            } else {
                ValueRow("Widget Type", value: isCustomWidget ? String(localized: "Custom") : ItemIcon.widgetTitle(draft.widgetType))
            }
            if sizeChoices.count > 1 {
                Picker("Size", selection: $draft.widgetSize) {
                    ForEach(sizeChoices) { Text($0.title).tag($0) }
                }
            }
        } footer: {
            if isNew {
                if isCustomWidget {
                    Text("Show any web page you choose.")
                } else if let description = manifest?.description {
                    Text(description)
                }
            }
        }
        .task {
            guard registry == nil, let client = store.client else { return }
            registry = try? await client.widgetTypes()
        }
        .onChange(of: draft.widgetType) { old, new in
            guard old != new else { return }
            widgetValues = [:]
            draft.widgetSize = sizeChoices.first ?? .medium
        }
        .onChange(of: sizeChoices) { _, choices in
            if !choices.contains(draft.widgetSize) {
                draft.widgetSize = choices.contains(.medium) ? .medium : (choices.first ?? .medium)
            }
        }

        if isCustomWidget {
            URLFieldSection(title: "Page URL", text: rawString("url"), prompt: "https://", footer: "Shown inside the widget.")
            Section {
                Picker("Referrer Policy", selection: rawString("iframe", "referrerPolicy")) {
                    Text("Default").tag("")
                    ForEach(Self.referrerPolicies, id: \.self) { Text(verbatim: $0).tag($0) }
                }
                FieldRow(title: "Allowed Features", text: rawString("iframe", "allow"), prompt: "autoplay; fullscreen")
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Toggle("Allow Fullscreen", isOn: Binding {
                    draft.raw[path: ["iframe", "allowFullscreen"]]?.boolValue != false
                } set: { on in
                    draft.raw[path: ["iframe", "allowFullscreen"]] = on ? nil : .bool(false)
                })
                IntervalPicker(
                    title: String(localized: "Reload Every"),
                    seconds: Binding {
                        draft.raw[path: ["iframe", "refreshInterval"]]?.doubleValue.map { max(1, Int(($0 / 1000).rounded())) }
                    } set: { value in
                        draft.raw[path: ["iframe", "refreshInterval"]] = value.map { .number(Double($0 * 1000)) }
                    },
                    presets: [10, 30, 60, 300, 900, 3600],
                    range: 1...86_400,
                    allowsNever: true,
                    fallback: 60
                )
            } footer: {
                Text("Reloads the page on a timer. Never keeps it loaded as is.")
            }
        } else if let manifest {
            WidgetFormSections(manifest: manifest, values: $widgetValues, size: draft.widgetSize.rawValue, itemId: isNew ? nil : draft.id)
        } else if !store.isServer {
            Section {
            } footer: {
                Text("Connect to Stackyard to change this widget's settings.")
            }
        }
    }

    private func typeChoices(_ registry: [WidgetManifest]) -> [(String, String)] {
        (registry.map { ($0.name, $0.label) } + [("custom", String(localized: "Custom"))])
            .sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }
    }

    private func rawString(_ path: String...) -> Binding<String> {
        Binding {
            draft.raw[path: path]?.stringValue ?? ""
        } set: { typed in
            let value = typed.trimmingCharacters(in: .whitespaces)
            draft.raw[path: path] = value.isEmpty ? nil : .string(typed)
        }
    }

    /// The widget as the web saves it: a fresh item from the form.
    private func builtWidget(_ item: Item) -> Item? {
        var out = Item(raw: ["id": .string(item.id), "type": .string("widget")])
        let name = item.label.trimmingCharacters(in: .whitespaces)
        out.label = String((name.isEmpty ? manifest?.label ?? String(localized: "Widget") : name).prefix(Item.nameMax))
        out.widgetType = item.widgetType
        out.widgetSize = item.widgetSize
        if isCustomWidget {
            guard let url = item.raw["url"]?.stringValue?.trimmingCharacters(in: .whitespaces), !url.isEmpty else {
                problem = String(localized: "Enter the page URL.")
                return nil
            }
            out.raw["url"] = .string(url)
            var iframe = item.raw["iframe"]?.objectValue ?? [:]
            if let ms = iframe["refreshInterval"]?.doubleValue, ms < 250 { iframe["refreshInterval"] = nil }
            out.raw["iframe"] = iframe.isEmpty ? nil : .object(iframe)
            return out
        }
        guard let manifest else {
            var kept = original
            kept.label = out.label
            kept.widgetSize = item.widgetSize
            return kept
        }
        let size = item.widgetSize.rawValue
        if let field = WidgetForm.missing(manifest.fields, widgetValues, size: size) {
            problem = String(localized: "Enter a value for \(field).")
            return nil
        }
        out.widgetConfig = WidgetForm.collect(manifest.fields, widgetValues, size: size)
        return out
    }

    @ViewBuilder private var folderFields: some View {
        Section {
            FieldRow(title: "Folder Name", text: $draft.label, prompt: "My Folder")
            NavigationLink {
                FolderAppsScreen(children: $draft.children, candidates: store.config.folderCandidates(for: draft))
            } label: {
                let count = draft.children.count
                ValueRow("Apps", value: count == 1 ? String(localized: "1 App") : String(localized: "\(count) Apps"))
            }
        } footer: {
            Text("Choose apps to add or remove from this folder.")
        }
    }

    // MARK: Actions

    /// The web editor's checks, in its order.
    private func validationProblem(_ item: Item) -> String? {
        guard item.kind == .app, !item.isSystem else { return nil }
        let href = item.href?.trimmingCharacters(in: .whitespaces) ?? ""
        if href.isEmpty { return String(localized: "Enter the app's URL.") }
        if href.count > Item.urlMax { return String(localized: "The URL can be at most \(Item.urlMax) characters.") }
        if activity.enabled, activity.pollSeconds == nil {
            return String(localized: "Live Activity polls every \(LiveActivity.pollMin) to \(LiveActivity.pollMax) seconds.")
        }
        if item.healthCheckEnabled {
            switch item.healthCheckKind {
            case .proxmox where item.proxmoxGuest == 0: return String(localized: "Choose a guest, or turn off Health Check.")
            case .container, .ping:
                if item.healthCheckTarget.trimmingCharacters(in: .whitespaces).isEmpty {
                    return String(localized: "Fill in the health check target, or turn off Health Check.")
                }
            default: break
            }
        }
        return nil
    }

    private func save() {
        var item = draft
        item.label = item.label.trimmingCharacters(in: .whitespaces)
        if item.kind == .app, !item.isSystem {
            item.href = item.href?.trimmingCharacters(in: .whitespaces)
            item.color = item.color
            item.tidyFixedLabel()
            activity.write(into: &item)
        }
        if let problem = validationProblem(item) {
            self.problem = problem
            return
        }
        if item.kind == .widget {
            guard let built = builtWidget(item) else { return }
            item = built
        }
        if case .new(_, let folderID) = target {
            store.config.save(item, inFolder: folderID)
        } else {
            store.config.save(item)
        }
        if item.kind == .folder { store.config.claimChildren(of: item.id) }
        dismiss()
    }

    private func optional(_ binding: Binding<String?>) -> Binding<String> {
        Binding { binding.wrappedValue ?? "" } set: { binding.wrappedValue = $0 }
    }
}
