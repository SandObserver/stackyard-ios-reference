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
    @State private var selection: String?
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.openStackyardSettingsAt) private var openSettingsAt
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var isFiltering: Bool { !query.isEmpty || filter != .all }

    /// iPhone: one stack, the editor as a sheet. iPad: the list beside the
    /// chosen item, as Mail, Notes and Settings do; a new item is a form sheet.
    var body: some View {
        Group {
            if sizeClass == .regular {
                NavigationSplitView {
                    list(selecting: true)
                        .navigationSplitViewColumnWidth(min: 320, ideal: 375, max: 420)
                } detail: {
                    detail
                }
            } else {
                NavigationStack { list(selecting: false) }
            }
        }
        .rowActionPresenters(actions)
        .onChange(of: store.config.items.map(\.id)) { _, ids in
            if let selection, !ids.contains(selection) { self.selection = nil }
        }
    }

    @ViewBuilder private var detail: some View {
        if let selection, let item = store.config.items.first(where: { $0.id == selection }) {
            if item.kind == .folder {
                NavigationStack { FolderScreen(folderID: item.id, actions: actions) }
                    .id(item.id)
            } else {
                ItemEditor(target: .edit(item), onClose: { self.selection = nil })
                    .id(item)
            }
        } else {
            ContentUnavailableView {
                Label { Text("No Item Selected") } icon: { MotionGlyph("sy-dashboard") }
            } description: {
                Text("Choose an app, widget or folder to edit it.")
            }
        }
    }

    private func list(selecting: Bool) -> some View {
        let config = store.config
        return List(selection: selecting ? $selection : .constant(nil)) {
                if isFiltering {
                    let results = config.matching(query, filter: filter)
                    if results.isEmpty {
                        ContentUnavailableView {
                            Label { Text("No Matches") } icon: { MotionGlyph("sy-search") }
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
                            Text("\(results.count) matches").foregroundStyle(Color.accessibleSecondary)
                        }
                    }
                } else {
                    if config.items.allSatisfy(\.isSystem) {
                        EmptyDashboard(
                            add: { editing = .new(.app, folderID: nil) },
                            importFile: { openSettingsAt(.general) }
                        )
                    }
                    reorderableSection(
                        String(localized: "Dock"),
                        items: config.dockItems,
                        footer: layoutDirection == .rightToLeft
                            ? String(localized: "\(config.dockItems.count) of \(StackyardConfig.dockMax) places used. Shown at the bottom of every page. Swipe left on an app to dock or undock it.")
                            : String(localized: "\(config.dockItems.count) of \(StackyardConfig.dockMax) places used. Shown at the bottom of every page. Swipe right on an app to dock or undock it."),
                        gauge: Double(config.dockItems.count) / Double(StackyardConfig.dockMax)
                    )
                    reorderableSection("Dashboard", items: config.pageItems, footer: nil)
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
            .searchScopes($filter, activation: .onSearchPresentation) {
                ForEach(ItemFilter.allCases) { Text($0.title).tag($0) }
            }
            .navigationTitle("Dashboard")
            .settingsCloseButton()
            .navigationDestination(for: String.self) { folderID in
                FolderScreen(folderID: folderID, actions: actions)
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    EditButton()
                        .disabled(isFiltering || config.items.isEmpty)
                }
                ToolbarSpacer(.fixed, placement: .primaryAction)
                ToolbarItem(placement: .primaryAction) {
                    AddMenu(editing: $editing, folderID: nil)
                }
            }
            .environment(\.editMode, $editMode)
            .environment(\.selectsRowsInPlace, selecting)
            .sheet(item: $editing) { target in
                ItemEditor(target: target)
            }
    }

    private func reorderableSection(_ title: String, items: [Item], footer: String?, gauge: Double? = nil) -> some View {
        Section {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                ItemRow(item: item, editing: $editing, actions: actions, move: move(in: items, at: index))
            }
            .onMove { source, destination in
                store.change(String(localized: "Reorder")) { $0.reorder(items, from: source, to: destination) }
            }
            .onDelete { offsets in
                if let index = offsets.first, !items[index].isSystem { actions.deleting = items[index] }
            }
        } header: {
            Text(title)
        } footer: {
            if let footer {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let gauge {
                        Image("sy-dock-shelf", variableValue: gauge)
                            .foregroundStyle(Color.accent)
                            .animation(.smooth, value: gauge)
                            .accessibilityHidden(true)
                    }
                    Text(footer).foregroundStyle(Color.accessibleSecondary)
                }
            }
        }
    }

    private func move(in items: [Item], at index: Int) -> RowMove {
        var move = RowMove()
        if index > 0 {
            move.up = { store.change(String(localized: "Reorder")) { $0.reorder(items, from: [index], to: index - 1) } }
        }
        if index < items.count - 1 {
            move.down = { store.change(String(localized: "Reorder")) { $0.reorder(items, from: [index], to: index + 2) } }
        }
        return move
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
    var move: RowMove?
    @Environment(ConfigStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize

    private var name: String { item.label.isEmpty ? String(localized: "Untitled") : item.label }

    @Environment(\.selectsRowsInPlace) private var selectsInPlace

    var body: some View {
        Group {
            if selectsInPlace {
                label.tag(item.id)
            } else if item.kind == .folder {
                NavigationLink(value: item.id) { label }
            } else {
                Button { editing = .edit(item) } label: { label }
                    .foregroundStyle(.primary)
            }
        }
        .deleteDisabled(item.isSystem)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !item.isSystem {
                Button { actions.deleting = item } label: { Label("Delete", image: "sy-trash") }
                    .tint(Color.swipeRed)
            }
            if item.kind == .app {
                Button { actions.moving = item } label: { Label("Move", image: "sy-folder") }
                    .tint(Color.swipeBlue)
            }
        }
        .swipeActions(edge: .leading) {
            if item.kind == .app, !item.isSystem {
                Button {
                    toggleDock()
                } label: {
                    Label(item.isDocked ? String(localized: "Undock") : String(localized: "Dock"), image: item.isDocked ? "sy-unpin" : "sy-pin")
                }
                .tint(Color.swipeOrange)
                .disabled(!item.isDocked && store.config.dockIsFull)
            }
        }
        .contextMenu { menu }
        .accessibilityActions {
            if let up = move?.up { Button("Move \(item.label) up", action: up) }
            if let down = move?.down { Button("Move \(item.label) down", action: down) }
        }
    }

    @ViewBuilder private var menu: some View {
        if let move {
            RowMoveButtons(move: move)
        }
        if item.kind == .app, !item.isSystem {
            Button { toggleDock() } label: {
                Label(item.isDocked ? String(localized: "Undock") : String(localized: "Dock"), image: item.isDocked ? "sy-unpin" : "sy-pin")
            }
            .disabled(!item.isDocked && store.config.dockIsFull)
        }
        if item.kind == .app {
            Button { actions.moving = item } label: { Label("Move to Folder", image: "sy-folder") }
        }
        if !item.isSystem {
            Button(role: .destructive) { actions.deleting = item } label: { Label("Delete", image: "sy-trash") }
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
                Text(name)
                if let detail {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(Color.accessibleSecondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Every row has a second line, so all rows in the list are one height.
    private var detail: String? {
        switch item.kind {
        case .folder:
            let count = item.children.count
            return String(localized: "\(count) apps")
        case .widget:
            return "\(ItemIcon.widgetTitle(item.widgetType)), \(item.widgetSize.title)"
        case .app:
            if item.isSystem { return item.hidden ? String(localized: "Stackyard Settings, Hidden") : String(localized: "Stackyard Settings") }
            return item.href.flatMap { URL(string: $0)?.host() } ?? String(localized: "No URL")
        }
    }

    private func toggleDock() {
        let docking = !item.isDocked
        do {
            try store.change(docking ? String(localized: "Add to Dock") : String(localized: "Remove from Dock")) { try $0.setDocked(item.id, docking) }
            announce(docking ? String(localized: "Added \(name) to the Dock") : String(localized: "Removed \(name) from the Dock"))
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
                String(localized: "Delete \"\(actions.deleting?.label ?? "")\"?"),
                isPresented: Binding { actions.deleting != nil } set: { if !$0 { actions.deleting = nil } },
                presenting: actions.deleting
            ) { item in
                Button("Delete", role: .destructive) {
                    let name = item.label.isEmpty ? String(localized: "Untitled") : item.label
                    withAnimation { store.change(String(localized: "Delete")) { $0.delete(item.id) } }
                    announce(String(localized: "Deleted \(name)"))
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

/// Shown while the dashboard holds only the Settings tile.
struct EmptyDashboard: View {
    let add: () -> Void
    let importFile: () -> Void
    var onWallpaper = false

    var body: some View {
        ContentUnavailableView {
            Label { Text("Nothing Stacked Yet") } icon: { MotionGlyph("sy-dashboard") }
        } description: {
            Text("Start stacking your apps, folders and widgets.")
        } actions: {
            if onWallpaper {
                Button("Add Apps", action: add)
                    .buttonStyle(.glassProminent)
                    .foregroundStyle(Color.onAccent)
            } else {
                Button("Add Apps", action: add)
                    .buttonStyle(.borderedProminent)
                    .foregroundStyle(Color.onAccent)
            }
            Button("Import a Backup, Homepage or Dashy Config", action: importFile)
        }
    }
}

extension EnvironmentValues {
    /// The row is chosen by the list's selection, not by its own button.
    @Entry var selectsRowsInPlace = false
}
