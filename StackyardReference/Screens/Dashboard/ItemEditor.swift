import SwiftUI

/// Add and edit form for apps, widgets and folders, shown as a sheet with
/// Cancel and Save.
struct ItemEditor: View {
    let target: EditorTarget
    /// Pushed onto a navigation stack instead of presented as a sheet.
    var pushed = false
    @Environment(ConfigStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Item
    @State private var original: Item
    @State private var health: HealthDraft
    @State private var confirmDiscard = false
    @State private var confirmDelete = false
    @State private var activity: LiveActivity
    @State private var guests: [ServerClient.Guest] = []
    @State private var guestProblem: String?
    @State private var variants: [ServerClient.IconHit.Variant] = []
    @State private var registry: [WidgetManifest]?
    @State private var widgetValues: [String: JSONValue]

    private static let referrerPolicies = [
        "no-referrer", "no-referrer-when-downgrade", "origin", "origin-when-cross-origin",
        "same-origin", "strict-origin", "strict-origin-when-cross-origin", "unsafe-url",
    ]

    private static let demoGuests = [100, 101, 102].map { ServerClient.Guest(vmid: $0, name: nil, type: nil, node: nil) }

    init(target: EditorTarget, pushed: Bool = false) {
        self.target = target
        self.pushed = pushed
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
        _health = State(initialValue: HealthDraft(start))
    }

    /// The health check fields, kept per kind while the editor is open.
    struct HealthDraft: Equatable {
        var kind: HealthCheckKind
        var container: String
        var ping: String
        var guest: Int

        init(_ item: Item) {
            kind = item.healthCheckKind
            container = item.healthCheckContainer
            ping = item.healthCheckPing
            guest = item.proxmoxGuest
        }

        var target: String { kind == .ping ? ping : container }
    }

    private var isNew: Bool {
        if case .new = target { true } else { false }
    }

    private var hasChanges: Bool {
        draft != original || activity != LiveActivity(original) || health != HealthDraft(original) || (draft.kind == .widget && widgetValues != original.widgetConfig)
    }

    private var deleteTitle: String {
        switch draft.kind {
        case .app: String(localized: "Delete App")
        case .widget: String(localized: "Delete Widget")
        case .folder: String(localized: "Delete Folder")
        }
    }

    private var title: String {
        switch (draft.kind, isNew) {
        case (.app, true): String(localized: "Add App")
        case (.widget, true): String(localized: "Add Widget")
        case (.folder, true): String(localized: "Add Folder")
        case (.app, false): String(localized: "Edit App")
        case (.widget, false): String(localized: "Edit Widget")
        case (.folder, false): String(localized: "Edit Folder")
        }
    }

    var body: some View {
        if pushed {
            form
        } else {
            NavigationStack { form }
                .interactiveDismissDisabled(hasChanges)
        }
    }

    /// Pushed, the system back button stays until there are changes; then
    /// Cancel replaces it so they cannot be lost by going back.
    private var form: some View {
            Form {
                switch draft.kind {
                case .app: appFields
                case .widget: widgetFields
                case .folder: folderFields
                }
                if !isNew, !draft.isSystem {
                    Section {
                        Button(deleteTitle, role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !pushed || hasChanges {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) {
                        if hasChanges { confirmDiscard = true } else { close() }
                    }
                    .confirmationDialog("Discard Changes?", isPresented: $confirmDiscard) {
                        Button("Discard Changes", role: .destructive) { close() }
                        Button("Keep Editing", role: .cancel) {}
                    }
                }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", role: .confirm) { save() }
                        .disabled((!draft.isSystem && draft.label.trimmingCharacters(in: .whitespaces).isEmpty) || (!isNew && !hasChanges) || validationProblem(draft) != nil)
                        .foregroundStyle(Color.onAccent)
                }
            }
            .alert(String(localized: "Delete \"\(draft.label)\"?"), isPresented: $confirmDelete) {
                Button("Delete", role: .destructive) {
                    store.change(String(localized: "Delete")) { $0.delete(draft.id) }
                    close()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                if draft.kind == .folder {
                    Text("The apps inside stay on the dashboard.")
                }
            }
            .navigationBarBackButtonHidden(pushed && hasChanges)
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
                Text("When hidden, open Settings from search or by its address.").foregroundStyle(Color.accessibleSecondary)
            }
        } else {
            Section {
                FieldRow(title: String(localized: "Name"), text: $draft.label, prompt: String(localized: "My App"))
                    .onChange(of: draft.label) { _, new in
                        if new.count > Item.nameMax { draft.label = String(new.prefix(Item.nameMax)) }
                    }
                NavigationLink {
                    IconPicker(iconUrl: $draft.iconUrl, label: draft.label)
                } label: {
                    LabeledContent("Icon") {
                        ItemIcon(item: draft)
                    }
                    .accessibilityValue(draft.iconUrl.map { $0.isEmpty ? String(localized: "First Letter") : String(localized: "Chosen") } ?? String(localized: "First Letter"))
                }
                .accessibilityLabel("Icon")
                if variants.count > 1 {
                    Picker("Variant", selection: optional($draft.iconUrl)) {
                        ForEach(variants, id: \.ref) { variant in
                            Text(variantTitle(variant.key)).tag(variant.ref)
                        }
                    }
                    .tint(Color.accessibleSecondary)
                }
            }
            .task(id: draft.iconUrl) { await loadVariants() }

            URLFieldSection(
                title: "URL",
                text: optional($draft.href),
                prompt: "https://app.example.com",
                footer: urlFooter
            )

            Section {
                ColorSwatches(
                    selection: Binding { draft.color ?? "auto" } set: { draft.color = $0 == "auto" ? nil : $0 },
                    swatches: [],
                    styles: ColorSwatches.tileStyles
                )
            } header: {
                Text("Tile Color")
            } footer: {
                Text("Auto follows Light and Dark mode.").foregroundStyle(Color.accessibleSecondary)
            }

            Section {
                Toggle("Health Check", isOn: $draft.healthCheckEnabled.animation())
                if draft.healthCheckEnabled {
                    StackedRow(title: Text("Type")) {
                        Picker("Type", selection: $health.kind) {
                            Text("Container").tag(HealthCheckKind.container)
                            Text("Ping").tag(HealthCheckKind.ping)
                            Text("Proxmox").tag(HealthCheckKind.proxmox)
                        }
                        .pickerStyle(.segmented)
                    }
                    healthCheckTargetField
                }
            } footer: {
                if !store.config.settings.healthChecks {
                    Text("Health checks are off in General.").foregroundStyle(Color.accessibleSecondary)
                } else if draft.healthCheckEnabled, health.kind == .proxmox, let guestProblem {
                    Text(guestProblem).foregroundStyle(Color.accessibleSecondary)
                } else if draft.healthCheckEnabled, health.kind == .proxmox, health.guest == 0 {
                    Text("Choose a guest to save, or turn off Health Check.").foregroundStyle(Color.accessibleSecondary)
                } else if draft.healthCheckEnabled, health.kind != .proxmox,
                          health.target.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text("Fill in the target to save, or turn off Health Check.").foregroundStyle(Color.accessibleSecondary)
                }
            }
            .task(id: draft.healthCheckEnabled && health.kind == .proxmox) { await loadGuests() }

            if draft.healthCheckEnabled, health.kind == .ping {
                ConnectionTest { await testPing() }
            }

            Section {
                Toggle("Allow Self-Signed Certificate", isOn: $draft.skipTlsVerify)
            } footer: {
                Text("Turn on only for a service on your own network that uses its own certificate. Applies to Ping and Live Activity.").foregroundStyle(Color.accessibleSecondary)
            }

            Section {
                NavigationLink {
                    FixedLabelScreen(item: $draft)
                } label: {
                    ValueRow(String(localized: "Fixed Label"), value: draft.fixedLabelOn ? String(localized: "On") : String(localized: "Off"))
                }
                NavigationLink {
                    LiveActivityScreen(activity: $activity, itemId: isNew ? nil : draft.id, skipTls: draft.skipTlsVerify)
                } label: {
                    ValueRow(String(localized: "Live Activity"), value: activity.enabled ? String(localized: "On") : String(localized: "Off"))
                }
            } header: {
                Text("Badge")
            } footer: {
                if let activityProblem {
                    Text(activityProblem).foregroundStyle(Color.accessibleSecondary)
                } else {
                    Text("A badge on the tile shows a short label of your own, or a live number from the app's API.").foregroundStyle(Color.accessibleSecondary)
                }
            }
        }

        Section {
            Toggle("Show in Dock", isOn: $draft.isDocked)
                .disabled(dockIsFull || draft.hidden)
        } footer: {
            if dockIsFull {
                Text("Dock full (\(StackyardConfig.dockMax)/\(StackyardConfig.dockMax)). Remove an app first.").foregroundStyle(Color.accessibleSecondary)
            }
        }
    }

    @ViewBuilder private var healthCheckTargetField: some View {
        switch health.kind {
        case .container:
            FieldRow(title: String(localized: "Container"), text: $health.container, prompt: "container-name")
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        case .ping:
            FieldRow(title: String(localized: "Ping URL"), text: $health.ping, prompt: "http://your-server-ip:port")
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        case .proxmox:
            Picker("Guest", selection: $health.guest) {
                Text("Choose a Guest").tag(0)
                ForEach(guestChoices) { guest in
                    Text(guest.name.map { "\($0) (\(guest.vmid))" } ?? String(localized: "Guest \(guest.vmid)")).tag(guest.vmid)
                }
            }
            .tint(Color.accessibleSecondary)
        }
    }

    /// The server's guests, plus a stored one it no longer lists.
    private var guestChoices: [ServerClient.Guest] {
        var list = store.isServer ? guests : Self.demoGuests
        let stored = health.guest
        if stored > 0, !list.contains(where: { $0.vmid == stored }) {
            list.insert(.init(vmid: stored, name: nil, type: nil, node: nil), at: 0)
        }
        return list
    }

    private var dockIsFull: Bool {
        !original.isDocked && !draft.isDocked && store.config.dockItems.count >= StackyardConfig.dockMax
    }

    private var urlFooter: LocalizedStringKey? {
        let href = draft.href?.trimmingCharacters(in: .whitespaces) ?? ""
        if href.isEmpty { return "Enter the app's URL." }
        if href.count > Item.urlMax { return "The URL can be at most \(Item.urlMax) characters." }
        if hrefHasLogin {
            return "Anyone who can open the dashboard can read a username and password in this link. Remove them and sign in on the service's own page."
        }
        return nil
    }

    private var activityProblem: String? {
        guard activity.enabled, activity.pollSeconds == nil else { return nil }
        return String(localized: "Live Activity polls every \(LiveActivity.pollMin) to \(LiveActivity.pollMax) seconds.")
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
        guard draft.healthCheckEnabled, health.kind == .proxmox, let client = store.client else { return }
        guestProblem = nil
        do throws(ServerError) {
            guests = try await client.proxmoxGuests()
            if guests.isEmpty { guestProblem = String(localized: "No VMs or containers found.") }
        } catch {
            guestProblem = error.message
        }
    }

    private func testPing() async -> (ok: Bool, message: String) {
        let url = health.target.trimmingCharacters(in: .whitespaces)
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
            FieldRow(title: String(localized: "Name"), text: $draft.label, prompt: manifest?.label ?? String(localized: "My Widget"))
                .onChange(of: draft.label) { _, new in
                    if new.count > Item.nameMax { draft.label = String(new.prefix(Item.nameMax)) }
                }
            if let registry {
                Picker("Widget Type", selection: Binding { draft.widgetType ?? "custom" } set: { draft.widgetType = $0 }) {
                    ForEach(typeChoices(registry), id: \.0) { name, label in
                        Text(label).tag(name)
                    }
                }
                .tint(Color.accessibleSecondary)
            } else {
                ValueRow(String(localized: "Widget Type"), value: isCustomWidget ? String(localized: "Custom") : ItemIcon.widgetTitle(draft.widgetType))
            }
            if sizeChoices.count > 1 {
                Picker("Size", selection: $draft.widgetSize) {
                    ForEach(sizeChoices) { Text($0.title).tag($0) }
                }
                .tint(Color.accessibleSecondary)
            }
        } footer: {
            if isNew {
                if isCustomWidget {
                    Text("Show any web page you choose.").foregroundStyle(Color.accessibleSecondary)
                } else if let description = manifest?.description {
                    Text(description).foregroundStyle(Color.accessibleSecondary)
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
                .tint(Color.accessibleSecondary)
                FieldRow(title: String(localized: "Allowed Features"), text: rawString("iframe", "allow"), prompt: "autoplay; fullscreen")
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
                Text("Reloads the page on a timer. Never keeps it loaded as is.").foregroundStyle(Color.accessibleSecondary)
            }
        } else if let manifest {
            WidgetFormSections(manifest: manifest, values: $widgetValues, size: draft.widgetSize.rawValue, itemId: isNew ? nil : draft.id)
            if let missing = validationProblem(draft) {
                Section {
                } footer: {
                    Text(missing).foregroundStyle(Color.accessibleSecondary)
                }
            }
        } else if !store.isServer {
            Section {
            } footer: {
                Text("Connect to Stackyard to change this widget's settings.").foregroundStyle(Color.accessibleSecondary)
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
        if WidgetForm.missing(manifest.fields, widgetValues, size: size) != nil { return nil }
        out.widgetConfig = WidgetForm.collect(manifest.fields, widgetValues, size: size)
        return out
    }

    @ViewBuilder private var folderFields: some View {
        Section {
            FieldRow(title: String(localized: "Folder Name"), text: $draft.label, prompt: String(localized: "My Folder"))
            NavigationLink {
                FolderAppsScreen(children: $draft.children, candidates: store.config.folderCandidates(for: draft))
            } label: {
                let count = draft.children.count
                ValueRow(String(localized: "Apps"), value: String(localized: "\(count) Apps"))
            }
        } footer: {
            Text("Choose apps to add or remove from this folder.").foregroundStyle(Color.accessibleSecondary)
        }
    }

    // MARK: Actions

    /// The web editor's checks, in its order.
    private func validationProblem(_ item: Item) -> String? {
        if item.kind == .widget {
            if isCustomWidget {
                let url = item.raw["url"]?.stringValue?.trimmingCharacters(in: .whitespaces) ?? ""
                return url.isEmpty ? String(localized: "Enter the page URL.") : nil
            }
            guard let manifest, let field = WidgetForm.missing(manifest.fields, widgetValues, size: item.widgetSize.rawValue) else { return nil }
            return String(localized: "Fill in \(field) to save.")
        }
        guard item.kind == .app, !item.isSystem else { return nil }
        let href = item.href?.trimmingCharacters(in: .whitespaces) ?? ""
        if href.isEmpty { return String(localized: "Enter the app's URL.") }
        if href.count > Item.urlMax { return String(localized: "The URL can be at most \(Item.urlMax) characters.") }
        if let activityProblem { return activityProblem }
        if item.healthCheckEnabled {
            switch health.kind {
            case .proxmox where health.guest == 0: return String(localized: "Choose a guest, or turn off Health Check.")
            case .container, .ping:
                if health.target.trimmingCharacters(in: .whitespaces).isEmpty {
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
            if health != HealthDraft(original) {
                item.writeHealthCheck(kind: health.kind, container: health.container, ping: health.ping, guest: health.guest)
            }
        }
        guard validationProblem(item) == nil else { return }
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

    private func close() {
        dismiss()
    }

    private func optional(_ binding: Binding<String?>) -> Binding<String> {
        Binding { binding.wrappedValue ?? "" } set: { binding.wrappedValue = $0 }
    }
}
