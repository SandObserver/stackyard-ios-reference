import SwiftUI

extension EnvironmentValues {
    @Entry var openStackyardSettings = EnvironmentAction<Void> {}
    @Entry var openStackyardSettingsAt = EnvironmentAction<AppTab> { _ in }
    @Entry var closeStackyardSettings = EnvironmentAction<Void> {}
    @Entry var homeActive = true
}

/// Whether the home pages are scrolling. Only the search pill reads it.
@Observable
final class PageMotion {
    var swiping = false
}

/// Stackyard's phone dashboard: pages of apps, folders and widgets on the
/// wallpaper, a page indicator and the Dock.
struct HomeScreen: View {
    @Environment(ConfigStore.self) private var store
    @State private var page: Int?
    @SceneStorage("home.page") private var savedPage = 0
    @State private var motion = PageMotion()
    @State private var openFolder: Item?
    @State private var folderRequest: Item?
    @State private var folderShown = false
    @State private var folderBlurred = false
    @State private var folderTitleShown = false
    @State private var hiddenFolder: String?
    @State private var searching = false
    @State private var refocusFolder: String?
    @State private var pillFocusRequest = 0
    @Environment(\.openStackyardSettings) private var openSettings
    @Environment(\.openStackyardSettingsAt) private var openSettingsAt
    @Environment(\.openURL) private var openURL
    @State private var folderFrames = FolderFrames()
    @State private var editing: EditorTarget?
    @State private var actions = RowActions()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @AppStorage(PrefKey.reduceTransparency) private var reduceTransparency = false

    var body: some View {
        ZStack {
            // Measure the screen once. Every position below is from the screen's
            // edges, so the Dock and an open folder never move after they appear.
            GeometryReader { proxy in
                let insets = proxy.safeAreaInsets
                let size = CGSize(
                    width: proxy.size.width + insets.leading + insets.trailing,
                    height: proxy.size.height + insets.top + insets.bottom
                )
                ZStack(alignment: .topLeading) {
                    ZStack(alignment: .topLeading) {
                        HomeWallpaper(size: size)
                        home(size: size, insets: insets)
                        if store.home.items.allSatisfy(\.isSystem) {
                            EmptyDashboard(
                                add: { openSettingsAt(.dashboard) },
                                importFile: { openSettingsAt(.general) },
                                onWallpaper: true
                            )
                            .padding(.vertical, 12)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
                            .padding(.horizontal, 24)
                            .frame(width: size.width, height: size.height)
                        }
                    }
                    .accessibilityHidden(covered)
                    FolderBackdrop(
                        blurred: (folderBlurred || searching) && !solidBackdrop,
                        duration: reduceMotion ? 0.2 : (searching ? Self.searchSeconds : folderBlurred ? 0.05 : 0.1),
                        delay: reduceMotion || folderBlurred || searching ? 0 : 0.03
                    )
                    .overlay(Color.black.opacity(dimOpacity))
                    .overlay(Color(.systemBackground).opacity(solidBackdrop && searching ? 1 : 0))
                    .frame(width: size.width, height: size.height)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    if let folder = openFolder {
                        FolderOverlay(folderID: folder.id, shown: folderShown, titleShown: folderTitleShown, source: reduceMotion ? nil : folderFrames.rects[folder.id], size: size, insets: insets) { setFolder(nil) }
                            .zIndex(1)
                    }
                }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .environment(\.homeScale, HomeMetrics(width: size.width, height: size.height, docked: true).scale)
                .ignoresSafeArea()
            }
            .ignoresSafeArea(.keyboard)
            if searching {
                HomeSearch(open: closeSearch, close: { closeSearch(nil) })
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.94, anchor: .bottom).combined(with: .opacity))
                    .zIndex(2)
            }
        }
        .environment(\.openFolder, EnvironmentAction { folderRequest = $0 })
        .onChange(of: folderRequest) { _, item in
            guard let item else { return }
            folderRequest = nil
            setFolder(item)
        }
        .environment(\.folderFrames, folderFrames)
        .environment(\.hiddenFolderID, hiddenFolder)
        .environment(\.refocusFolderID, refocusFolder)
        .sheet(item: $editing) { ItemEditor(target: $0) }
        .rowActionPresenters(actions)
        .modifier(HomeActionAnnouncements(actions: actions))
        .onChange(of: QuickActionInbox.shared.forHome, initial: true) { _, action in
            guard let action else { return }
            QuickActionInbox.shared.forHome = nil
            if openFolder != nil { setFolder(nil) }
            switch action {
            case .search: if !searching { openSearch() }
            case .settings: break
            }
        }
    }

    private static let searchSeconds = 0.3

    private var covered: Bool { openFolder != nil || searching }

    private var solidBackdrop: Bool { reduceTransparency || systemReduceTransparency }

    private var dimOpacity: Double {
        if searching { return solidBackdrop ? 0 : 0.24 }
        guard folderBlurred else { return 0 }
        if solidBackdrop { return 0.6 }
        return contrast == .increased ? 0.55 : 0.16
    }

    private func openSearch() {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: Self.searchSeconds)) { searching = true }
    }

    /// Opens the item picked in search once search is gone. Presenting
    /// Settings before then fails.
    private func closeSearch(_ item: Item?) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: Self.searchSeconds)) {
            searching = false
        } completion: {
            if let item { run(item) }
            if item?.kind != .folder { pillFocusRequest += 1 }
        }
    }

    private func run(_ item: Item) {
        switch item.kind {
        case .folder: setFolder(item)
        case .app:
            if item.isSystem {
                openSettings()
            } else if let href = item.href, let url = URL(string: href) {
                openURL(url)
            }
        case .widget: break
        }
    }

    private func setFolder(_ folder: Item?) {
        if reduceMotion {
            let fade = Animation.easeInOut(duration: 0.2)
            if let folder {
                guard openFolder == nil else { return }
                refocusFolder = nil
                hiddenFolder = folder.id
                openFolder = folder
                Task { @MainActor in
                    withAnimation(fade) { folderShown = true; folderTitleShown = true; folderBlurred = true }
                }
            } else {
                guard folderShown else { return }
                let closing = openFolder?.id
                withAnimation(fade) { folderShown = false; folderTitleShown = false; folderBlurred = false } completion: {
                    if !folderShown { openFolder = nil; hiddenFolder = nil; refocusFolder = closing }
                }
            }
            return
        }
        // Open on the next frame. Opening in the same frame skips the zoom.
        if let folder {
            guard openFolder == nil else { return }
            refocusFolder = nil
            hiddenFolder = folder.id
            openFolder = folder
            Task { @MainActor in
                withAnimation(.easeOut(duration: 0.05)) { folderBlurred = true }
                withAnimation(.spring(duration: 0.25, bounce: 0.15)) { folderShown = true }
                withAnimation(.easeOut(duration: 0.15).delay(0.1)) { folderTitleShown = true }
            }
        } else {
            guard folderShown else { return }
            let closing = openFolder?.id
            withAnimation(.easeOut(duration: 0.05).delay(0.02)) { folderTitleShown = false }
            withAnimation(.easeInOut(duration: 0.1).delay(0.03)) { folderBlurred = false }
            withAnimation(.easeInOut(duration: 0.14)) { folderShown = false } completion: {
                if !folderShown { openFolder = nil; hiddenFolder = nil; refocusFolder = closing }
            }
        }
    }

    private func home(size: CGSize, insets: EdgeInsets) -> some View {
        let config = store.home
        let metrics = HomeMetrics(width: size.width, height: size.height, docked: !config.dockItems.isEmpty)
        let sideways = size.width > size.height
        let gridTop = sideways ? max(insets.top, 18 * metrics.scale) : insets.top
        let gridBottom = sideways ? 8 * metrics.scale : insets.bottom
        let grid = HomeGrid(
            metrics: metrics,
            gridWidth: size.width - 2 * max(metrics.sideMargin, insets.leading, insets.trailing),
            gridHeight: max(1, size.height - gridTop - gridBottom - metrics.dockHeight - metrics.dockZone),
            screenWidth: size.width,
            labels: config.settings.labelsMode.showsOnPhones,
            items: config.pageItems
        )
        let dock = DockGeometry(metrics: metrics, screenWidth: size.width, iconSize: grid.iconSize, count: config.dockItems.count)
        return ZStack(alignment: .top) {
            keyboardShortcuts(pageCount: grid.pages.count)
            pages(grid, config: config)
                .frame(height: grid.height)
                .padding(.top, gridTop)
            VStack(spacing: metrics.pillGap) {
                SearchPill(count: grid.pages.count, page: $page, savedPage: $savedPage, motion: motion, height: metrics.pillHeight, focusRequest: pillFocusRequest, openSearch: openSearch)
                    .frame(height: metrics.pillHeight)
                    .opacity(searching ? 0 : 1)
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .leading) {
                        if let credit = store.todaysPhoto?.credit {
                            ShortPhotoCredit(credit: credit)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.7), radius: 2, y: 1)
                                .tint(.white)
                                .frame(maxWidth: Double(size.width) / 2 - 72 - metrics.sideMargin, alignment: .leading)
                                .padding(.leading, max(metrics.sideMargin, insets.leading) + 4)
                                .opacity(searching ? 0 : 1)
                                .transition(.opacity)
                        }
                    }
                    .animation(.easeOut(duration: 0.2), value: store.todaysPhoto?.credit)
                if !config.dockItems.isEmpty {
                    Dock(items: config.dockItems, geometry: dock, editing: $editing, actions: actions)
                }
            }
            .padding(.bottom, dock.bottom + (config.dockItems.isEmpty ? metrics.pillGap : 0))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .frame(width: size.width, height: size.height)
    }

    private func keyboardShortcuts(pageCount: Int) -> some View {
        let idle = openFolder == nil && !searching
        return Group {
            Button("Search") { openSearch() }
                .keyboardShortcut("f", modifiers: .command)
            Button("Settings") { openSettings() }
                .keyboardShortcut(",", modifiers: .command)
            Button("Previous Page") { turnPage(-1, count: pageCount) }
                .keyboardShortcut(.leftArrow, modifiers: .command)
            Button("Next Page") { turnPage(1, count: pageCount) }
                .keyboardShortcut(.rightArrow, modifiers: .command)
        }
        .disabled(!idle)
        .overlay {
            if openFolder != nil {
                Button("Close Folder") { setFolder(nil) }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    private func turnPage(_ step: Int, count: Int) {
        let target = (page ?? 0) + step
        guard target >= 0, target < count else { return }
        withAnimation(reduceMotion ? nil : .smooth) { page = target }
    }

    private func pages(_ grid: HomeGrid, config: StackyardConfig) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                let byID = Dictionary(config.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                ForEach(Array(grid.pages.enumerated()), id: \.offset) { index, placements in
                    HomeGridLayout(grid: grid) {
                        ForEach(placements) { placement in
                            if let item = byID[placement.id] {
                                HomeTile(item: item, grid: grid, editing: $editing, actions: actions)
                                    .layoutValue(key: PlacementKey.self, value: placement)
                            }
                        }
                    }
                    .frame(width: grid.width, height: grid.height, alignment: .topLeading)
                    .containerRelativeFrame(.horizontal)
                    .id(index)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .scrollPosition(id: $page)
        .onAppear {
            if page == nil { page = min(max(0, savedPage), max(0, grid.pages.count - 1)) }
        }
        .onScrollPhaseChange { [motion] _, phase in motion.swiping = phase.isScrolling }
        .scrollClipDisabled()
    }
}

/// Every size of one home grid, worked out once per layout pass.
nonisolated struct HomeGrid: Equatable {
    let metrics: HomeMetrics
    let columns: Int
    let rows: Int
    let cellWidth: Double
    let columnGap: Double
    let rowGap: Double
    let rowHeight: Double
    let width: Double
    let height: Double
    /// The icon size before labels shrink it. The Dock uses this one.
    let iconSize: Double
    let iconSide: Double
    let folderSide: Double
    let labels: Bool
    let pages: [[HomePlacement]]

    init(metrics: HomeMetrics, gridWidth: Double, gridHeight: Double, screenWidth: Double, labels: Bool, items: [Item]) {
        self.metrics = metrics
        self.labels = labels
        let tallest = items.map { HomeLayout.footprint(of: $0).height }.max() ?? 1
        let count = HomeMetrics.cellCount(gridWidth: gridWidth, gridHeight: gridHeight, scale: metrics.scale, screenWidth: screenWidth, labels: labels, tallest: tallest)
        columns = count.columns
        rows = count.rows
        rowGap = metrics.rowGap
        rowHeight = (gridHeight - rowGap * Double(rows - 1)) / Double(rows)
        let sizes = Set(items.filter { $0.kind == .widget }.map(\.widgetSize))
        cellWidth = HomeLayout.columnWidth(gridWidth: gridWidth, rowHeight: rowHeight, rowGap: rowGap, columns: columns, sizes: sizes)
        columnGap = cellWidth * HomeMetrics.columnGap
        width = cellWidth * Double(columns) + columnGap * Double(columns - 1)
        height = gridHeight
        iconSize = min(cellWidth, gridHeight / Double(rows) * 0.8, (74 * metrics.scale).rounded()).rounded()
        iconSide = labels ? (iconSize * 0.82).rounded() : iconSize
        folderSide = labels ? (iconSize * 0.85).rounded() : iconSize
        pages = HomeLayout.pack(items, columns: columns, rows: rows)
    }

    var widgetCorner: Double { (iconSize * 0.392).rounded() }

    func frame(of placement: HomePlacement) -> CGRect {
        CGRect(
            x: Double(placement.column) * (cellWidth + columnGap),
            y: Double(placement.row) * (rowHeight + rowGap),
            width: cellWidth * Double(placement.width) + columnGap * Double(placement.width - 1),
            height: rowHeight * Double(placement.height) + rowGap * Double(placement.height - 1)
        )
    }
}

private nonisolated struct PlacementKey: LayoutValueKey {
    static let defaultValue = HomePlacement(id: "", column: 0, row: 0, width: 1, height: 1)
}

/// Places each tile in its grid cells. SwiftUI mirrors the placement in
/// right-to-left layouts.
private nonisolated struct HomeGridLayout: Layout {
    let grid: HomeGrid

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: grid.width, height: grid.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            let frame = grid.frame(of: subview[PlacementKey.self])
            subview.place(
                at: CGPoint(x: bounds.minX + frame.midX, y: bounds.minY + frame.midY),
                anchor: .center,
                proposal: ProposedViewSize(frame.size)
            )
        }
    }
}

extension LabelsMode {
    var showsOnPhones: Bool { self == .always || self == .phone }
}

/// The pill above the Dock. It reads Search and opens search; a tap on its
/// leading or trailing end turns the page. Briefly after a page turn it
/// shows the system page control instead.
private struct SearchPill: View {
    let count: Int
    @Binding var page: Int?
    @Binding var savedPage: Int
    let motion: PageMotion
    let height: Double
    let focusRequest: Int
    let openSearch: () -> Void
    @State private var paging = false
    @State private var bump = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let dotsSeconds = 0.6

    private var swiping: Bool { motion.swiping }

    private var showsDots: Bool { (paging || swiping) && count > 1 }

    /// Both layers take part in layout, so the pill keeps its width as
    /// Search and the dots swap.
    private var face: some View {
        ZStack {
            PageControl(count: count, page: $page) { bump += 1 }
                .padding(.horizontal, 14)
                .frame(minHeight: height)
                .accessibilityHidden(true)
                .opacity(showsDots ? 1 : 0)
                .allowsHitTesting(showsDots)
            Button(action: openSearch) {
                Label("Search", image: "sy-search")
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 16)
                    .frame(minHeight: height)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .overlay { if count > 1 { pageZones } }
            .opacity(showsDots ? 0 : 1)
            .allowsHitTesting(!showsDots)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var pageZones: some View {
        GeometryReader { proxy in
            let side = max(24, proxy.size.width * 0.3)
            HStack(spacing: 0) {
                zone { turn(-1) }.frame(width: side)
                Spacer(minLength: 0)
                zone { turn(1) }.frame(width: side)
            }
        }
    }

    private func zone(_ action: @escaping () -> Void) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
    }

    private func turn(_ step: Int) {
        let target = (page ?? 0) + step
        guard target >= 0, target < count else { return openSearch() }
        withAnimation(reduceMotion ? nil : .smooth) { page = target }
    }

    var body: some View {
        let current = page ?? 0
        face
        .homeGlass(Capsule(), interactive: true)
        .frame(minHeight: 44)
        .animation(reduceMotion ? nil : .easeOut(duration: showsDots ? 0.1 : 0.25), value: showsDots)
        .onChange(of: page) { paging = true; bump += 1 }
        .onChange(of: swiping) { paging = true; bump += 1 }
        .onChange(of: page) { _, new in if let new { savedPage = new } }
        .task(id: bump) {
            guard paging, !swiping else { return }
            try? await Task.sleep(for: .seconds(Self.dotsSeconds))
            if !Task.isCancelled { paging = false }
        }
        .modifier(SearchPillAccessibility(count: count, current: current, page: $page, focusRequest: focusRequest, openSearch: openSearch))
        .accessibilityShowsLargeContentViewer {
            Label("Search", image: "sy-search")
        }
    }
}

private struct SearchPillAccessibility: ViewModifier {
    let count: Int
    let current: Int
    @Binding var page: Int?
    let focusRequest: Int
    let openSearch: () -> Void
    @AccessibilityFocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Search")
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(count > 1 ? String(localized: "Page \(current + 1) of \(count)") : "")
        .accessibilityHint(count > 1 ? String(localized: "Swipe up or down to change page.") : "")
        .accessibilityAction { openSearch() }
        .accessibilityFocused($focused)
        .onChange(of: focusRequest) {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(100))
                focused = true
            }
        }
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: withAnimation { page = min(count - 1, current + 1) }
            case .decrement: withAnimation { page = max(0, current - 1) }
            @unknown default: break
            }
        }
    }
}

private struct Dock: View {
    let items: [Item]
    let geometry: DockGeometry
    @Binding var editing: EditorTarget?
    let actions: RowActions

    var body: some View {
        HStack(spacing: geometry.spacing) {
            ForEach(items) { item in
                AppTile(item: item, iconSide: geometry.iconSide, showsLabel: false, editing: $editing, actions: actions)
                    .frame(width: geometry.iconSide)
            }
        }
        .padding(.horizontal, geometry.padding)
        .frame(width: geometry.width, height: geometry.height)
        .environment(\.iconOnGlass, true)
        .homeGlass(RoundedRectangle(cornerRadius: geometry.corner, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Dock")
    }
}

extension View {
    /// Liquid Glass at the Display tab's Glass setting, or a solid fill when
    /// Reduce Transparency is on in the app or in iOS. For controls only.
    func homeGlass<S: Shape>(_ shape: S, interactive: Bool = false) -> some View {
        modifier(HomeGlass(shape: shape, interactive: interactive))
    }
}

private struct HomeGlass<S: Shape>: ViewModifier {
    let shape: S
    let interactive: Bool
    @AppStorage(PrefKey.glass) private var glass = 0.0
    @AppStorage(PrefKey.reduceTransparency) private var reduceTransparency = false
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency

    func body(content: Content) -> some View {
        if reduceTransparency || systemReduceTransparency {
            content.background(Color(.secondarySystemBackground), in: shape)
        } else {
            content
                .background(.regularMaterial.opacity(glass), in: shape)
                .glassEffect(Glass.clear.interactive(interactive), in: shape)
        }
    }
}

/// A system blur whose strength animates between none and full.
private struct FolderBackdrop: UIViewRepresentable {
    let blurred: Bool
    let duration: Double
    let delay: Double

    func makeUIView(context: Context) -> UIVisualEffectView {
        let view = UIVisualEffectView(effect: nil)
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIVisualEffectView, context: Context) {
        guard blurred != (view.effect != nil) else { return }
        let effect = blurred ? UIBlurEffect(style: .systemUltraThinMaterial) : nil
        UIView.animate(withDuration: duration, delay: delay, options: [.beginFromCurrentState, .curveEaseInOut]) {
            view.effect = effect
        }
    }
}

