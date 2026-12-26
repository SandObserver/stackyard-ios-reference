import SwiftUI

enum EditorTarget: Identifiable, Hashable {
    case new(ItemKind, folderID: String?)
    case edit(Item)

    var id: String {
        switch self {
        case .new(let kind, let folderID): "new-\(kind.rawValue)-\(folderID ?? "")"
        case .edit(let item): item.id
        }
    }
}

struct DashboardScreen: View {
    @Environment(ConfigStore.self) private var store
    @State private var query = ""
    @State private var filter = ItemFilter.all
    @State private var editMode = EditMode.inactive
    @State private var editing: EditorTarget?
    @State private var actions = RowActions()

    private var isFiltering: Bool { !query.isEmpty || filter != .all }

    var body: some View {
        let config = store.config

        NavigationStack {
            List {
                Section {
                    Picker("Filter by type", selection: $filter) {
                        ForEach(ItemFilter.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                if isFiltering {
                    let results = config.matching(query, filter: filter)
                    if results.isEmpty {
                        ContentUnavailableView {
                            Label("No matches.", image: "sy-search")
                        } actions: {
                            Button("Clear Filter") {
                                query = ""
                                filter = .all
                            }
                        }
                    } else {
                        Section {
                            ForEach(results) { item in
                                ItemRow(item: item, editing: $editing, actions: actions)
                            }
                        } footer: {
                            Group {
                                Text(results.count == 1 ? "1 match" : "\(results.count) matches")
                            }
                            .foregroundStyle(Color.accessibleSecondary)
                        }
                    }
                } else if config.items.isEmpty {
                    ContentUnavailableView {
                        Label("No Items", image: "sy-dashboard")
                    } description: {
                        Text("Apps, widgets and folders you add appear here and on your dashboard.")
                    }
                } else {
                    reorderableSection("Dock", items: config.dockItems, footer: "Shown at the bottom of every page.")
                    reorderableSection("Dashboard", items: config.pageItems, footer: nil)
                }
            }
            .disabled(store.isReadOnly)
            .navigationSubtitle(store.isReadOnly ? "View Only" : "")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
            .navigationTitle("Dashboard")
            .settingsCloseButton()
            .navigationDestination(for: String.self) { folderID in
                FolderScreen(folderID: folderID, actions: actions)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(editMode.isEditing ? "Done" : "Reorder") {
                        withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                    }
                    .disabled(isFiltering)
                }
                ToolbarItem(placement: .primaryAction) {
                    AddMenu(editing: $editing, folderID: nil)
                }
            }
            .environment(\.editMode, $editMode)
            .sheet(item: $editing) { target in
                ItemEditor(target: target)
            }
        }
        .rowActionPresenters(actions)
    }

    private func reorderableSection(_ title: String, items: [Item], footer: String?) -> some View {
        Section {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                ItemRow(item: item, editing: $editing, actions: actions)
                    .accessibilityAction(named: "Move \(item.label) up") {
                        guard index > 0 else { return }
                        store.config.reorder(items, from: [index], to: index - 1)
                    }
                    .accessibilityAction(named: "Move \(item.label) down") {
                        guard index < items.count - 1 else { return }
                        store.config.reorder(items, from: [index], to: index + 2)
                    }
            }
            .onMove { source, destination in
                store.config.reorder(items, from: source, to: destination)
            }
        } header: {
            Group {
                Text(title)
            }
            .foregroundStyle(Color.accessibleSecondary)
        } footer: {
            if let footer {
                Text(footer).foregroundStyle(Color.accessibleSecondary)
            }
        }
    }
}

struct AddMenu: View {
    @Binding var editing: EditorTarget?
    let folderID: String?

    var body: some View {
        Menu {
            Button { editing = .new(.app, folderID: folderID) } label: { Label("App", image: "sy-app") }
            if folderID == nil {
                Button { editing = .new(.widget, folderID: nil) } label: { Label("Widget", image: "sy-widget") }
                Button { editing = .new(.folder, folderID: nil) } label: { Label("Folder", image: "sy-folder") }
            }
        } label: {
            Label("Add New", image: "sy-plus")
        }
    }
}

/// Swipe and confirmation state shared by the dashboard and folder lists.
@Observable
final class RowActions {
    var deleting: Item?
    var moving: Item?
    var dockFull = false
}

struct ItemRow: View {
    let item: Item
    @Binding var editing: EditorTarget?
    let actions: RowActions
    @Environment(ConfigStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if item.kind == .folder {
                NavigationLink(value: item.id) { label }
            } else {
                Button { editing = .edit(item) } label: { label }
                    .foregroundStyle(.primary)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !item.isSystem {
                Button { actions.deleting = item } label: { Label("Delete", image: "sy-trash") }
                    .tint(Color.swipeRed)
            }
            if item.kind == .app {
                Button { actions.moving = item } label: { Label("Move", image: "sy-folder") }
                    .tint(Color.swipeIndigo)
            }
        }
        .swipeActions(edge: .leading) {
            if item.kind == .app {
                Button {
                    toggleDock()
                } label: {
                    Label(item.isDocked ? "Undock" : "Dock", image: item.isDocked ? "sy-unpin" : "sy-pin")
                }
                .tint(Color.swipeOrange)
            }
        }
    }

    /// Puts the tile above the text at accessibility sizes, so long names and
    /// URLs get the full row width.
    private var label: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            ItemIcon(item: item)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.label.isEmpty ? "Untitled" : item.label)
                if let detail {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(Color.accessibleSecondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var detail: String? {
        switch item.kind {
        case .folder:
            let count = item.children.count
            return count == 1 ? "1 app" : "\(count) apps"
        case .widget:
            let type = ItemIcon.widgetTitle(item.widgetType)
            return type == item.label ? nil : type
        case .app:
            if item.isSystem { return "Stackyard Settings" }
            return item.href.flatMap { URL(string: $0)?.host() }
        }
    }

    private func toggleDock() {
        do {
            try store.config.setDocked(item.id, !item.isDocked)
        } catch {
            actions.dockFull = true
        }
    }
}

extension View {
    /// The delete confirmation, Move to Folder sheet and Dock-full alert for
    /// rows that share `actions`.
    func rowActionPresenters(_ actions: RowActions) -> some View {
        modifier(RowActionPresenters(actions: actions))
    }
}

private struct RowActionPresenters: ViewModifier {
    @Bindable var actions: RowActions
    @Environment(ConfigStore.self) private var store

    func body(content: Content) -> some View {
        content
            .sheet(item: $actions.moving) { item in
                MoveToFolderSheet(itemID: item.id)
            }
            .alert(
                "Delete \"\(actions.deleting?.label ?? "")\"?",
                isPresented: Binding { actions.deleting != nil } set: { if !$0 { actions.deleting = nil } },
                presenting: actions.deleting
            ) { item in
                Button("Delete", role: .destructive) {
                    withAnimation { store.config.delete(item.id) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { item in
                if item.kind == .folder {
                    Text("The apps inside stay on the dashboard.")
                }
            }
            .alert("Dock Full", isPresented: $actions.dockFull) {
                Button("OK") {}
            } message: {
                Text("Dock full (\(StackyardConfig.dockMax)/\(StackyardConfig.dockMax)). Remove an app first.")
            }
    }
}
