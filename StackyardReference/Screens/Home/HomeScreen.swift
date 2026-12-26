import SwiftUI

extension EnvironmentValues {
    @Entry var openStackyardSettings: () -> Void = {}
    @Entry var closeStackyardSettings: () -> Void = {}
}

/// Stackyard's phone dashboard: pages of apps, folders and widgets on the
/// wallpaper, a page indicator and the Dock.
struct HomeScreen: View {
    @Environment(ConfigStore.self) private var store
    @State private var page: Int? = 0
    @State private var openFolder: Item?
    @State private var editing: EditorTarget?
    @State private var actions = RowActions()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Measure the screen once. Every position below is from the screen's
        // edges, so the Dock and an open folder never move after they appear.
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            let size = CGSize(
                width: proxy.size.width + insets.leading + insets.trailing,
                height: proxy.size.height + insets.top + insets.bottom
            )
            ZStack(alignment: .topLeading) {
                home(size: size, insets: insets)
                    .blur(radius: openFolder == nil ? 0 : 9)
                    .brightness(openFolder == nil ? 0 : -0.16)
                    .accessibilityHidden(openFolder != nil)
                if let folder = openFolder {
                    FolderOverlay(folderID: folder.id, size: size, insets: insets) { setFolder(nil) }
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.4).combined(with: .opacity))
                        .zIndex(1)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .ignoresSafeArea()
        }
        .background {
            Image("Wallpaper")
                .resizable()
                .scaledToFill()
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
        .environment(\.openFolder, { setFolder($0) })
        .sheet(item: $editing) { ItemEditor(target: $0) }
        .rowActionPresenters(actions)
    }

    private func setFolder(_ folder: Item?) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.35, bounce: 0.15)) {
            openFolder = folder
        }
    }

    private func home(size: CGSize, insets: EdgeInsets) -> some View {
        let config = store.config
        let metrics = HomeMetrics(width: size.width, height: size.height, docked: !config.dockItems.isEmpty)
        let grid = HomeGrid(
            metrics: metrics,
            gridWidth: size.width - 2 * max(metrics.sideMargin, insets.leading, insets.trailing),
            gridHeight: max(1, size.height - insets.top - insets.bottom - metrics.dockHeight - metrics.dockZone),
            screenWidth: size.width,
            labels: config.settings.labelsMode.showsOnPhones,
            items: config.pageItems
        )
        let dock = DockGeometry(metrics: metrics, screenWidth: size.width, iconSize: grid.iconSize, count: config.dockItems.count)
        return ZStack(alignment: .top) {
            pages(grid, config: config)
                .frame(height: grid.height)
                .padding(.top, insets.top)
            VStack(spacing: metrics.pillGap) {
                PageIndicator(count: grid.pages.count, page: $page)
                    .frame(height: metrics.pillHeight)
                if !config.dockItems.isEmpty {
                    Dock(items: config.dockItems, geometry: dock, editing: $editing, actions: actions)
                }
            }
            .padding(.bottom, dock.bottom + (config.dockItems.isEmpty ? metrics.pillGap : 0))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .frame(width: size.width, height: size.height)
    }

    private func pages(_ grid: HomeGrid, config: StackyardConfig) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(Array(grid.pages.enumerated()), id: \.offset) { index, placements in
                    HomeGridLayout(grid: grid) {
                        ForEach(placements) { placement in
                            if let item = config.items.first(where: { $0.id == placement.id }) {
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
        .scrollClipDisabled()
    }
}

/// Every size of one home grid, worked out once per layout pass.
nonisolated struct HomeGrid {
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

/// One dot per page in a glass pill. VoiceOver adjusts it to change page.
private struct PageIndicator: View {
    let count: Int
    @Binding var page: Int?

    var body: some View {
        if count > 1 {
            HStack(spacing: 9) {
                ForEach(0..<count, id: \.self) { index in
                    Circle()
                        .fill(Color.primary.opacity(index == (page ?? 0) ? 1 : 0.35))
                        .frame(width: 7, height: 7)
                }
            }
            .padding(.horizontal, 12)
            .frame(maxHeight: .infinity)
            .homeGlass(Capsule())
            .accessibilityElement()
            .accessibilityLabel("Page")
            .accessibilityValue("\((page ?? 0) + 1) of \(count)")
            .accessibilityAdjustableAction { direction in
                let current = page ?? 0
                switch direction {
                case .increment: withAnimation { page = min(count - 1, current + 1) }
                case .decrement: withAnimation { page = max(0, current - 1) }
                @unknown default: break
                }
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
        .homeGlass(RoundedRectangle(cornerRadius: geometry.corner, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Dock")
    }
}

extension View {
    /// Liquid Glass at the Display tab's Glass setting, or a solid fill when
    /// Reduce Transparency is on in the app or in iOS.
    func homeGlass<S: Shape>(_ shape: S) -> some View {
        modifier(HomeGlass(shape: shape))
    }
}

private struct HomeGlass<S: Shape>: ViewModifier {
    let shape: S
    @AppStorage(PrefKey.glass) private var glass = 0.5
    @AppStorage(PrefKey.reduceTransparency) private var reduceTransparency = false
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency

    func body(content: Content) -> some View {
        if reduceTransparency || systemReduceTransparency {
            content.background(Color(.secondarySystemBackground), in: shape)
        } else {
            content.glassEffect(glass < 0.5 ? .clear : .regular, in: shape)
        }
    }
}
