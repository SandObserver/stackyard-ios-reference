import SwiftUI

extension EnvironmentValues {
    @Entry var openFolder = EnvironmentAction<Item> { _ in }
    @Entry var settingsZoom: Namespace.ID?
    @Entry var folderFrames: FolderFrames?
    @Entry var hiddenFolderID: String?
    @Entry var refocusFolderID: String?
}

extension Item {
    var spokenName: String {
        if !label.isEmpty { return label }
        switch kind {
        case .widget: return ItemIcon.widgetTitle(widgetType)
        case .app: return href.flatMap { URL(string: $0)?.host() } ?? String(localized: "Untitled")
        case .folder: return String(localized: "Untitled")
        }
    }
}

func announceHomeChange(_ text: String) {
    Task { @MainActor in
        try? await Task.sleep(for: .milliseconds(500))
        AccessibilityNotification.Announcement(text).post()
    }
}

/// Where each folder icon sits on screen. Written while the grid scrolls, so
/// it is a plain class: writes must not redraw the home screen.
final class FolderFrames {
    var rects: [String: CGRect] = [:]
}

/// The open folder's glass. It resizes from the folder icon's frame and
/// corner at 0 to the panel's at 1.
struct FolderGlass: View, Animatable {
    var progress: Double
    let source: CGRect
    let target: CGRect
    let sourceCorner: CGFloat
    let targetCorner: CGFloat

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let t = progress
        let x = source.minX + (target.minX - source.minX) * t
        let y = source.minY + (target.minY - source.minY) * t
        let width = source.width + (target.width - source.width) * t
        let height = source.height + (target.height - source.height) * t
        let shape = RoundedRectangle(cornerRadius: sourceCorner + (targetCorner - sourceCorner) * t, style: .continuous)
        Color.clear
            .frame(width: max(width, 1), height: max(height, 1))
            .contentShape(shape)
            .homeGlass(shape)
            .offset(x: x, y: y)
            .accessibilityHidden(true)
    }
}

/// At 0 the view lies exactly on `source`; at 1 it fills `target`.
struct FolderZoom: ViewModifier, Animatable {
    var progress: Double
    let source: CGRect?
    let target: CGRect

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let source = source.flatMap { $0.width > 0 && target.width > 0 && target.height > 0 ? $0 : nil } ?? target
        let sx = source.width / target.width
        let sy = source.height / target.height
        content
            .scaleEffect(x: 1 + (sx - 1) * (1 - progress), y: 1 + (sy - 1) * (1 - progress), anchor: .topLeading)
            .offset(
                x: (source.minX - sx * target.minX) * (1 - progress),
                y: (source.minY - sy * target.minY) * (1 - progress)
            )
    }
}

/// Corner of a home screen icon as a share of its side. Same as ICON_R.
let homeIconCorner: CGFloat = 0.26

struct TilePreview: Shape {
    static let space = "tile"
    let icon: CGRect
    let corner: CGFloat

    func path(in rect: CGRect) -> Path {
        let frame = icon.isEmpty ? rect : icon.offsetBy(dx: rect.minX, dy: rect.minY)
        return Path(roundedRect: frame, cornerRadius: corner, style: .continuous)
    }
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
            FolderTile(item: item, iconSide: grid.folderSide, showsLabel: grid.labels, editing: $editing, actions: actions)
        case .widget:
            WidgetCard(item: item, corner: grid.widgetCorner, editing: $editing, actions: actions)
                .aspectRatio(widgetShape, contentMode: .fit)
        }
    }
}

private extension HomeTile {
    var widgetShape: CGFloat {
        let design = HomeLayout.design(of: item.widgetSize)
        return design.width / design.height
    }
}

/// An app icon with its optional name. Opens the app's address, or Settings
/// for the Settings app.
struct AppTile: View {
    let item: Item
    let iconSide: Double
    let showsLabel: Bool
    var labelOnGlass = false
    var alignment: Alignment = .center
    @Binding var editing: EditorTarget?
    let actions: RowActions
    @Environment(\.openURL) private var openURL
    @Environment(ConfigStore.self) private var store
    @Environment(\.openStackyardSettings) private var openSettings
    @Environment(\.settingsZoom) private var settingsZoom
    @State private var iconFrame: CGRect = .zero

    var body: some View {
        Button {
            if item.isSystem {
                openSettings()
            } else if let href = item.href, let url = URL(string: href) {
                openURL(url)
            }
        } label: {
            VStack(spacing: 4) {
                ItemIcon(item: item, fixedSide: iconSide, cornerRatio: homeIconCorner, finished: true)
                    .overlay(alignment: .topTrailing) {
                        if let badge = store.tileBadges[item.id] { TileBadge(visual: badge) }
                    }
                    .settingsZoomSource(item.isSystem ? settingsZoom : nil, corner: iconSide * homeIconCorner)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(TilePreview.space)) } action: { iconFrame = $0 }
                if showsLabel {
                    TileLabel(text: item.label, onGlass: labelOnGlass)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
            .contentShape(Rectangle())
            .coordinateSpace(.named(TilePreview.space))
        }
        .buttonStyle(.plain)
        .contentShape(.contextMenuPreview, TilePreview(icon: iconFrame, corner: iconSide * homeIconCorner))
        .accessibilityLabel(item.spokenName)
        .accessibilityValue(store.tileBadges[item.id]?.spoken ?? "")
        .contextMenu { TileMenu(item: item, editing: $editing, actions: actions) }
    }
}

/// A folder: up to nine of its apps in a 3 by 3 grid on glass. Opens the
/// folder.
struct FolderTile: View {
    let item: Item
    let iconSide: Double
    let showsLabel: Bool
    @Binding var editing: EditorTarget?
    let actions: RowActions
    @Environment(ConfigStore.self) private var store
    @Environment(\.openFolder) private var openFolder
    @Environment(\.folderFrames) private var folderFrames
    @Environment(\.hiddenFolderID) private var hiddenFolderID
    @Environment(\.refocusFolderID) private var refocusFolderID
    @AccessibilityFocusState private var focused: Bool
    @State private var iconFrame: CGRect = .zero

    var body: some View {
        let all = store.home.children(of: item.id)
        let children = Array(all.prefix(9))
        let padding = (iconSide * 0.1).rounded()
        let gap = (iconSide * 0.04).rounded()
        let cell = (iconSide - padding * 2 - gap * 2) / 3
        Button { openFolder(item) } label: {
            VStack(spacing: 4) {
                VStack(spacing: gap) {
                    ForEach(0..<3, id: \.self) { row in
                        HStack(spacing: gap) {
                            ForEach(0..<3, id: \.self) { column in
                                let index = row * 3 + column
                                if index < children.count {
                                    ItemIcon(item: children[index], fixedSide: cell, cornerRatio: 0.28)
                                } else {
                                    Color.clear.frame(width: cell, height: cell)
                                }
                            }
                        }
                    }
                }
                .padding(padding)
                .environment(\.iconOnGlass, true)
                .frame(width: iconSide, height: iconSide)
                .homeGlass(RoundedRectangle(cornerRadius: (iconSide * homeIconCorner).rounded(), style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if let badge = store.tileBadges[item.id] { TileBadge(visual: badge) }
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { [id = item.id] rect in
                    folderFrames?.rects[id] = rect
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(TilePreview.space)) } action: { iconFrame = $0 }
                .opacity(hiddenFolderID == item.id ? 0 : 1)
                if showsLabel {
                    TileLabel(text: item.label)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .coordinateSpace(.named(TilePreview.space))
        }
        .buttonStyle(.plain)
        .contentShape(.contextMenuPreview, TilePreview(icon: iconFrame, corner: (iconSide * homeIconCorner).rounded()))
        .accessibilityLabel(item.spokenName)
        .accessibilityValue(String(localized: "\(all.count) apps"))
        .accessibilityHint("Opens the folder.")
        .accessibilityFocused($focused)
        .contextMenu { TileMenu(item: item, editing: $editing, actions: actions) }
        .task(id: refocusFolderID) {
            guard refocusFolderID == item.id else { return }
            try? await Task.sleep(for: .milliseconds(100))
            focused = true
        }
    }
}

/// A widget's card: the web's card fill and edge, with the widget drawn at
/// its design size and scaled to fit, as the web scales its frame.
struct WidgetCard: View {
    let item: Item
    let corner: Double
    @Binding var editing: EditorTarget?
    let actions: RowActions
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @AppStorage(PrefKey.iconStyle) private var iconStyle = IconStyle.standard
    @AppStorage(PrefKey.reduceTransparency) private var reduceTransparency = false

    var body: some View {
        let design = HomeLayout.design(of: item.widgetSize)
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        GeometryReader { proxy in
            let scale = proxy.size.width / design.width
            content
                .id(item.widgetSize)
                .transition(.blurReplace)
                .frame(width: design.width, height: design.height)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .background { card(shape) }
        .clipShape(shape)
        .containerShape(shape)
        .overlay { if !clear { edge(shape) } }
        .environment(\.colorScheme, fixedDark || clear ? .dark : colorScheme)
        .contentShape(.contextMenuPreview, shape)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isSummaryElement)
        .contextMenu { TileMenu(item: item, editing: $editing, actions: actions) }
    }

    @ViewBuilder private var content: some View {
        switch item.widgetType {
        case "clock": ClockWidget(item: item)
        case "weather": WeatherWidget(item: item)
        case "nowplaying": NowPlayingWidget(item: item)
        case "system-summary": SystemSummaryWidget(item: item)
        case "dns": DNSWidget(item: item)
        case "dashboard-switch": DashboardSwitchWidget(item: item)
        case "backup": BackupWidget(item: item)
        case "github": GitHubWidget(item: item)
        case "upnext": UpNextWidget(item: item)
        case "connections": ConnectionsWidget(item: item)
        case "books": BooksWidget(item: item)
        case "disk-health": DiskHealthWidget(item: item)
        case "downloads": DownloadsWidget(item: item)
        default:
            VStack(spacing: 8) {
                StackyardIcon(ItemIcon.widgetSymbol(item.widgetType) ?? "widget", size: 28)
                Text(item.label.isEmpty ? ItemIcon.widgetTitle(item.widgetType) : item.label)
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .combine)
        }
    }

    /// Now Playing and Disk Health keep their graphite card in Light, as their manifests ask.
    /// Widgets whose manifest marks them clear in the dashboard's Clear style.
    private var clear: Bool {
        guard iconStyle == .clear, !reduceTransparency, !systemReduceTransparency, contrast != .increased else { return false }
        switch item.widgetType {
        case "backup", "books", "connections", "dns", "github", "system-summary", "upnext": return true
        case "clock": return item.raw["widgetConfig"]?.objectValue?["clockStyle"]?.stringValue != "captain"
        default: return false
        }
    }

    @ViewBuilder private func card(_ shape: RoundedRectangle) -> some View {
        if clear {
            Color.clear.homeGlass(shape)
        } else {
            shape.fill(fill)
        }
    }

    private var fixedDark: Bool { item.widgetType == "nowplaying" || item.widgetType == "disk-health" }

    private var dark: Bool { fixedDark || colorScheme == .dark }

    /// --card-graphite for Now Playing and Disk Health; the weather frame paints its own day
    /// white; every other demo widget sits on --card-dark or --glass-bg, which
    /// are both #1C1C1E in Dark and white in Light.
    private var fill: Color {
        switch item.widgetType {
        case "nowplaying", "disk-health": Color(red: 0x2C / 255, green: 0x2C / 255, blue: 0x2E / 255)
        case "weather": .white
        default: Color(.secondarySystemGroupedBackground)
        }
    }

    /// The 1 pt --glass-border plus the inset top and bottom hairlines of
    /// --card-edge-hi and --card-edge-lo.
    private func edge(_ shape: RoundedRectangle) -> some View {
        let border: Color = contrast == .increased
            ? (dark ? .white.opacity(0.35) : .black.opacity(0.35))
            : (dark ? .white.opacity(0.09) : .black.opacity(0.06))
        let high: Color = dark ? .white.opacity(0.16) : .white.opacity(0.9)
        let low: Color = dark ? .white.opacity(0.05) : .black.opacity(0.05)
        return ZStack {
            shape.strokeBorder(border, lineWidth: 1)
            shape.inset(by: 1).stroke(
                LinearGradient(stops: [
                    .init(color: high, location: 0),
                    .init(color: .clear, location: 0.08),
                    .init(color: .clear, location: 0.92),
                    .init(color: low, location: 1),
                ], startPoint: .top, endPoint: .bottom),
                lineWidth: 1
            )
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// An app or folder name: white with a shadow, or the primary text colour on
/// the solid panel of an open folder under Reduce Transparency.
private struct TileLabel: View {
    let text: String
    var onGlass = false
    @AppStorage(PrefKey.reduceTransparency) private var reduceTransparency = false
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency

    var body: some View {
        let solid = onGlass && (reduceTransparency || systemReduceTransparency)
        Text(text)
            .font(.caption)
            .foregroundStyle(solid ? Color.primary : Color.white)
            .shadow(color: .black.opacity(solid ? 0 : 0.7), radius: solid ? 0 : 2, y: solid ? 0 : 1)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if item.kind == .widget, !sizeChoices.isEmpty {
            ControlGroup {
                ForEach(WidgetSize.allCases) { size in
                    Toggle(isOn: Binding { item.widgetSize == size } set: { if $0 { resize(to: size) } }) {
                        Label(size.title, image: "sy-\(size.rawValue)")
                    }
                    .disabled(!sizeChoices.contains(size))
                }
            }
            .controlGroupStyle(.palette)
        }
        Button { editing = .edit(item) } label: {
            Label(editTitle, image: "sy-edit")
        }
        if item.kind == .app && !item.isSystem {
            Button {
                do {
                    try store.change(item.isDocked ? String(localized: "Remove from Dock") : String(localized: "Add to Dock")) { try $0.setDocked(item.id, !item.isDocked) }
                    announceHomeChange(item.isDocked ? String(localized: "Removed from Dock") : String(localized: "Added to Dock"))
                } catch {
                    actions.dockFull = true
                }
            } label: {
                Label(item.isDocked ? String(localized: "Remove from Dock") : String(localized: "Add to Dock"), image: item.isDocked ? "sy-unpin" : "sy-pin")
            }
            .disabled(!item.isDocked && store.home.dockIsFull)
        }
        if item.kind == .app {
            Button { actions.moving = item } label: {
                Label("Move to Folder", image: "sy-folder")
            }
        }
        if !item.isSystem {
            Section {
                Button(role: .destructive) { actions.deleting = item } label: {
                    Label("Delete", image: "sy-trash")
                }
            }
        }
    }

    /// The sizes the widget's type and view allow, like the editor's Size picker.
    private var sizeChoices: [WidgetSize] {
        if item.widgetType == "custom" { return WidgetSize.allCases }
        guard let manifest = store.widgetTypes.first(where: { $0.name == item.widgetType }) else { return [] }
        return manifest.sizes(for: item.raw["widgetConfig"]?.objectValue ?? [:]).compactMap(WidgetSize.init(rawValue:))
    }

    private func resize(to size: WidgetSize) {
        guard size != item.widgetSize, sizeChoices.contains(size) else { return }
        var updated = item
        updated.widgetSize = size
        let animation: Animation = reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.5, bounce: 0.15)
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            withAnimation(animation) { store.change(String(localized: "Resize")) { $0.save(updated) } }
            announceHomeChange(String(localized: "Size: \(size.title)"))
        }
    }

    private var editTitle: String {
        switch item.kind {
        case .app: String(localized: "Edit App")
        case .widget: String(localized: "Edit Widget")
        case .folder: String(localized: "Edit Folder")
        }
    }
}

/// An open folder: its name and apps over the blurred dashboard, at the web
/// app's panel sizes. A tap outside the panel or the VoiceOver escape gesture
/// closes it.
struct FolderOverlay: View {
    let folderID: String
    let shown: Bool
    let titleShown: Bool
    let source: CGRect?
    let size: CGSize
    let insets: EdgeInsets
    let close: () -> Void
    @Environment(ConfigStore.self) private var store
    @State private var editing: EditorTarget?
    @State private var actions = RowActions()
    @State private var page: Int? = 0
    @AccessibilityFocusState private var titleFocused: Bool
    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        let folder = store.home.items.first { $0.id == folderID }
        let children = folder.map { store.home.children(of: $0.id) } ?? []
        let pages = stride(from: 0, to: max(children.count, 1), by: 9).map {
            Array(children[$0..<min($0 + 9, children.count)])
        }
        let labels = store.home.settings.labelsMode.showsOnPhones
        let scale = HomeMetrics(width: size.width, height: size.height, docked: true).scale
        let f = FolderGeometry(scale: scale, screenWidth: size.width, screenHeight: size.height, topInset: insets.top)
        ZStack(alignment: .topLeading) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { close() }
                .accessibilityHidden(true)
            title(folder, f: f)
            let target = CGRect(x: f.boxLeft, y: f.boxTop, width: f.boxWidth, height: f.boxHeight)
            let start = source.flatMap { $0.width > 0 ? $0 : nil } ?? target
            Group {
                FolderGlass(
                    progress: shown ? 1 : 0,
                    source: start,
                    target: target,
                    sourceCorner: (start.width * homeIconCorner).rounded(),
                    targetCorner: f.corner
                )
                panel(pages, f: f, labels: labels)
                    .environment(\.layoutDirection, layoutDirection)
                    .padding(.leading, f.boxLeft)
                    .padding(.top, f.boxTop)
                    .modifier(FolderZoom(progress: shown ? 1 : 0, source: source, target: target))
            }
            .opacity(source == nil && !shown ? 0 : 1)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close() }
        .onChange(of: folder == nil) { _, gone in
            if gone { close() }
        }
        .task(id: titleShown) {
            guard titleShown else { return }
            try? await Task.sleep(for: .milliseconds(100))
            titleFocused = true
        }
        .sheet(item: $editing) { ItemEditor(target: $0) }
        .rowActionPresenters(actions)
        .modifier(HomeActionAnnouncements(actions: actions))
    }

    private func title(_ folder: Item?, f: FolderGeometry) -> some View {
        Text(folder?.label ?? "")
            .font(.system(size: f.titleSize, weight: .bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .frame(width: f.boxWidth - f.titleInset, alignment: .leading)
            .padding(.leading, f.titleInset)
            .environment(\.layoutDirection, layoutDirection)
            .padding(.leading, f.boxLeft)
            .padding(.top, f.titleTop)
            .opacity(titleShown ? 1 : 0)
            .accessibilityLabel(folder?.spokenName ?? "")
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused($titleFocused)
    }

    private func panel(_ pages: [[Item]], f: FolderGeometry, labels: Bool) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(Array(pages.enumerated()), id: \.offset) { index, apps in
                    VStack(spacing: f.gap) {
                        ForEach(0..<3, id: \.self) { row in
                            HStack(spacing: f.gap) {
                                ForEach(0..<3, id: \.self) { column in
                                    let i = row * 3 + column
                                    if i < apps.count {
                                        AppTile(item: apps[i], iconSide: f.iconSide, showsLabel: labels, labelOnGlass: true, alignment: .top, editing: $editing, actions: actions)
                                            .frame(width: f.iconSide, height: f.iconSide, alignment: .top)
                                    } else {
                                        Color.clear.frame(width: f.iconSide, height: f.iconSide)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.top, f.topPadding)
                    .environment(\.iconOnGlass, true)
                    .frame(width: f.boxWidth, height: f.boxHeight, alignment: .top)
                    .id(index)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $page)
        .scrollIndicators(.hidden)
        .scrollDisabled(pages.count < 2)
        .frame(width: f.boxWidth, height: f.boxHeight)
        .overlay(alignment: .bottom) {
            if pages.count > 1 {
                PageControl(count: pages.count, page: $page)
                    .frame(height: f.boxHeight - f.topPadding - f.iconSide * 3 - f.gap * 2)
            }
        }
    }
}

struct HomeActionAnnouncements: ViewModifier {
    let actions: RowActions
    @Environment(ConfigStore.self) private var store
    @State private var movingFrom: String?

    func body(content: Content) -> some View {
        content
            .onChange(of: actions.deleting?.id) { old, new in
                guard let old, new == nil else { return }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(300))
                    if store.config.item(old) == nil { announceHomeChange(String(localized: "Deleted")) }
                }
            }
            .onChange(of: actions.moving?.id) { old, new in
                if let new {
                    movingFrom = store.config.folder(containing: new)?.id
                } else if let old {
                    moved(old)
                }
            }
    }

    private func moved(_ id: String) {
        guard store.config.item(id) != nil else { return }
        let folder = store.config.folder(containing: id)
        guard folder?.id != movingFrom else { return }
        announceHomeChange(folder.map { String(localized: "Moved to \($0.spokenName)") } ?? String(localized: "Moved to Dashboard"))
    }
}

private extension View {
    /// The Settings icon is where Settings zooms open from and back into.
    @ViewBuilder
    func settingsZoomSource(_ namespace: Namespace.ID?, corner: CGFloat) -> some View {
        if let namespace {
            matchedTransitionSource(id: SettingsZoom.id, in: namespace) {
                $0.clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            }
        } else {
            self
        }
    }
}

enum SettingsZoom {
    static let id = "settings"
}
