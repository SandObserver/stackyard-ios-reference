import SwiftUI

extension EnvironmentValues {
    @Entry var openFolder: (Item) -> Void = { _ in }
    @Entry var folderZoom: Namespace.ID?
}

/// One item on the home grid, drawn by its kind.
struct HomeTile: View {
    let item: Item
    let grid: HomeGrid
    @Binding var editing: EditorTarget?
    let actions: RowActions

    var body: some View {
        switch item.kind {
        case .app:
            AppTile(item: item, iconSide: grid.iconSide, showsLabel: grid.labels, editing: $editing, actions: actions)
        case .folder:
            FolderTile(item: item, iconSide: grid.iconSide, showsLabel: grid.labels, editing: $editing, actions: actions)
        case .widget:
            WidgetCard(item: item, corner: grid.widgetCorner, editing: $editing, actions: actions)
        }
    }
}

/// An app icon with its optional name. Opens the app's address, or Settings
/// for the Settings app.
struct AppTile: View {
    let item: Item
    let iconSide: Double
    let showsLabel: Bool
    @Binding var editing: EditorTarget?
    let actions: RowActions
    @Environment(\.openURL) private var openURL
    @Environment(\.openStackyardSettings) private var openSettings

    var body: some View {
        Button {
            if item.isSystem {
                openSettings()
            } else if let href = item.href, let url = URL(string: href) {
                openURL(url)
            }
        } label: {
            VStack(spacing: 4) {
                ItemIcon(item: item, fixedSide: iconSide)
                if showsLabel {
                    TileLabel(text: item.label)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.label)
        .contextMenu { TileMenu(item: item, editing: $editing, actions: actions) }
    }
}

/// A folder: up to nine of its apps in a glass square. Opens the folder.
struct FolderTile: View {
    let item: Item
    let iconSide: Double
    let showsLabel: Bool
    @Binding var editing: EditorTarget?
    let actions: RowActions
    @Environment(ConfigStore.self) private var store
    @Environment(\.openFolder) private var openFolder
    @Environment(\.folderZoom) private var zoom

    var body: some View {
        let children = store.config.children(of: item.id)
        let mini = (iconSide * 0.22).rounded()
        Button { openFolder(item) } label: {
            VStack(spacing: 4) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(mini), spacing: iconSide * 0.06), count: 3), spacing: iconSide * 0.06) {
                    ForEach(children.prefix(9)) { child in
                        ItemIcon(item: child, fixedSide: mini)
                    }
                }
                .frame(width: iconSide, height: iconSide, alignment: .center)
                .homeGlass(RoundedRectangle(cornerRadius: iconSide * 0.225, style: .continuous))
                .zoomSource(id: item.id, in: zoom)
                if showsLabel {
                    TileLabel(text: item.label)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.label)
        .accessibilityValue(children.count == 1 ? "1 app" : "\(children.count) apps")
        .accessibilityHint("Opens the folder.")
        .contextMenu { TileMenu(item: item, editing: $editing, actions: actions) }
    }
}

/// A widget's card. Round one draws its glyph and name only.
struct WidgetCard: View {
    let item: Item
    let corner: Double
    @Binding var editing: EditorTarget?
    let actions: RowActions

    var body: some View {
        VStack(spacing: 8) {
            StackyardIcon(ItemIcon.widgetSymbol(item.widgetType), size: 28)
            Text(item.label.isEmpty ? ItemIcon.widgetTitle(item.widgetType) : item.label)
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .homeGlass(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: corner, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isSummaryElement)
        .contextMenu { TileMenu(item: item, editing: $editing, actions: actions) }
    }
}

/// An app or folder name on the wallpaper.
private struct TileLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.7), radius: 2, y: 1)
            .lineLimit(1)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityHidden(true)
    }
}

/// The long-press menu for a home tile.
struct TileMenu: View {
    let item: Item
    @Binding var editing: EditorTarget?
    let actions: RowActions
    @Environment(ConfigStore.self) private var store

    var body: some View {
        Button { editing = .edit(item) } label: {
            Label(editTitle, image: "sy-edit")
        }
        if item.kind == .app && !item.isSystem {
            Button {
                do {
                    try store.config.setDocked(item.id, !item.isDocked)
                } catch {
                    actions.dockFull = true
                }
            } label: {
                Label(item.isDocked ? "Remove from Dock" : "Add to Dock", image: item.isDocked ? "sy-unpin" : "sy-pin")
            }
        }
        if item.kind != .folder && !item.isSystem {
            Button { actions.moving = item } label: {
                Label("Move to Folder", image: "sy-folder")
            }
        }
        if !item.isSystem {
            Button(role: .destructive) { actions.deleting = item } label: {
                Label("Delete", image: "sy-trash")
            }
        }
    }

    private var editTitle: String {
        switch item.kind {
        case .app: "Edit App"
        case .widget: "Edit Widget"
        case .folder: "Edit Folder"
        }
    }
}

private extension View {
    @ViewBuilder
    func zoomSource(id: String, in namespace: Namespace.ID?) -> some View {
        if let namespace {
            matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }
}

/// An open folder: its name and apps over the blurred dashboard. A tap
/// outside the panel, a swipe down or the VoiceOver escape gesture closes it.
struct FolderOverlay: View {
    let folderID: String
    @Environment(ConfigStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var editing: EditorTarget?
    @State private var actions = RowActions()
    @ScaledMetric private var iconSide: CGFloat = 60

    var body: some View {
        let folder = store.config.items.first { $0.id == folderID }
        let children = folder.map { store.config.children(of: $0.id) } ?? []
        ZStack {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { dismiss() }
                .accessibilityHidden(true)
            VStack(spacing: 24) {
                Text(folder?.label ?? "")
                    .font(.largeTitle.bold())
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.5), radius: 3)
                    .accessibilityAddTraits(.isHeader)
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: 3), spacing: 20) {
                        ForEach(children) { child in
                            AppTile(item: child, iconSide: min(iconSide, 72), showsLabel: true, editing: $editing, actions: actions)
                        }
                    }
                    .padding(24)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxWidth: 340, maxHeight: 420)
                .fixedSize(horizontal: false, vertical: true)
                .homeGlass(RoundedRectangle(cornerRadius: 38, style: .continuous))
            }
            .padding(24)
        }
        .presentationBackground(.ultraThinMaterial)
        .accessibilityAction(.escape) { dismiss() }
        .onChange(of: folder == nil) { _, gone in
            if gone { dismiss() }
        }
        .sheet(item: $editing) { ItemEditor(target: $0) }
        .rowActionPresenters(actions)
    }
}
