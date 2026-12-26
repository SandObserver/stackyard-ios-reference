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
    @State private var folderShown = false
    @State private var folderBlurred = false
    @State private var folderTitleShown = false
    @State private var hiddenFolder: String?
    @State private var searching = false
    @State private var folderFrames = FolderFrames()
    @State private var editing: EditorTarget?
    @State private var actions = RowActions()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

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
                        Image("Wallpaper")
                            .resizable()
                            .scaledToFill()
                            .frame(width: size.width, height: size.height)
                            .clipped()
                            .accessibilityHidden(true)
                        home(size: size, insets: insets)
                    }
                    .accessibilityHidden(covered)
                    FolderBackdrop(
                        blurred: folderBlurred,
                        duration: reduceMotion ? 0.2 : (folderBlurred ? 0.05 : 0.1),
                        delay: reduceMotion || folderBlurred ? 0 : 0.03
                    )
                    .overlay(Color.black.opacity(folderBlurred ? 0.16 : 0))
                    .frame(width: size.width, height: size.height)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    if searching {
                        scrim
                            .frame(width: size.width, height: size.height)
                            .transition(.opacity)
                    }
                    if let folder = openFolder {
                        FolderOverlay(folderID: folder.id, shown: folderShown, titleShown: folderTitleShown, source: reduceMotion ? nil : folderFrames.rects[folder.id], size: size, insets: insets) { setFolder(nil) }
                            .zIndex(1)
                    }
                }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .ignoresSafeArea()
            }
            .ignoresSafeArea(.keyboard)
            if searching {
                HomeSearch { setSearch(false) }
                    .transition(.opacity)
                    .zIndex(2)
            }
        }
        .environment(\.openFolder, { setFolder($0) })
        .environment(\.folderFrames, folderFrames)
        .environment(\.hiddenFolderID, hiddenFolder)
        .sheet(item: $editing) { ItemEditor(target: $0) }
        .rowActionPresenters(actions)
    }

    private var covered: Bool { openFolder != nil || searching }

    /// One frosted sheet over the whole screen, tinted with the web's
    /// --spot-scrim.
    private var scrim: some View {
        Rectangle()
            .fill(.ultraThinMaterial)
            .overlay(colorScheme == .dark
                ? Color.black.opacity(0.62)
                : Color(red: 242 / 255, green: 242 / 255, blue: 247 / 255).opacity(0.9))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func setSearch(_ on: Bool) {
        withAnimation(.easeOut(duration: 0.3)) { searching = on }
    }

    private func setFolder(_ folder: Item?) {
        if reduceMotion {
            let fade = Animation.easeInOut(duration: 0.2)
            if let folder {
                guard openFolder == nil else { return }
                hiddenFolder = folder.id
                openFolder = folder
                Task { @MainActor in
                    withAnimation(fade) { folderShown = true; folderTitleShown = true; folderBlurred = true }
                }
            } else {
                guard folderShown else { return }
                withAnimation(fade) { folderShown = false; folderTitleShown = false; folderBlurred = false } completion: {
                    if !folderShown { openFolder = nil; hiddenFolder = nil }
                }
            }
            return
        }
        // Open on the next frame. Opening in the same frame skips the zoom.
        if let folder {
            guard openFolder == nil else { return }
            hiddenFolder = folder.id
            openFolder = folder
            Task { @MainActor in
                withAnimation(.easeOut(duration: 0.05)) { folderBlurred = true }
                withAnimation(.spring(duration: 0.25, bounce: 0.15)) { folderShown = true }
                withAnimation(.easeOut(duration: 0.15).delay(0.1)) { folderTitleShown = true }
            }
        } else {
            guard folderShown else { return }
            withAnimation(.easeOut(duration: 0.05).delay(0.02)) { folderTitleShown = false }
            withAnimation(.easeInOut(duration: 0.1).delay(0.03)) { folderBlurred = false }
            withAnimation(.easeInOut(duration: 0.14)) { folderShown = false } completion: {
                if !folderShown { openFolder = nil; hiddenFolder = nil }
            }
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
                SearchPill(count: grid.pages.count, page: $page, scale: metrics.scale, height: metrics.pillHeight) {
                    setSearch(true)
                }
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

/// The pill above the Dock. It reads Search and opens search. For a few
/// seconds after a page turn it shows one dot per page; a tap then steps one
/// page toward the tap.
private struct SearchPill: View {
    let count: Int
    @Binding var page: Int?
    let scale: Double
    let height: Double
    let openSearch: () -> Void
    @State private var paging = false
    @State private var bump = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let maxDots = 10
    private static let dotsSeconds = 3.0

    private var dot: Double { (8 * scale).rounded() }
    private var dotGap: Double { (5 * scale).rounded() }
    private var dotPad: Double { (14 * scale).rounded() }
    private var searchWidth: Double { max((96 * scale).rounded(), 92) }
    private var dotsWidth: Double {
        Double(min(count, Self.maxDots)) * (dot + dotGap) - dotGap + dotPad * 2
    }
    private var showsDots: Bool { paging && count > 1 }

    var body: some View {
        let current = page ?? 0
        ZStack {
            HStack(spacing: (5 * scale).rounded()) {
                Image("sy-search")
                    .resizable()
                    .scaledToFit()
                    .frame(width: (12 * scale).rounded(), height: (12 * scale).rounded())
                Text("Search")
                    .font(.system(size: max(11, 12 * scale), weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.7), radius: 2, y: 1)
            .opacity(showsDots ? 0 : 1)
            HStack(spacing: dotGap) {
                ForEach(0..<min(count, Self.maxDots), id: \.self) { index in
                    Circle()
                        .fill(Color.white.opacity(index == current ? 1 : 0.35))
                        .frame(width: dot, height: dot)
                        .scaleEffect(index == current ? 1.2 : 1)
                }
            }
            .opacity(showsDots ? 1 : 0)
        }
        .frame(width: showsDots ? dotsWidth : searchWidth, height: height)
        .homeGlass(Capsule())
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .onTapGesture(coordinateSpace: .local) { point in tap(at: point.x) }
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: showsDots)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: current)
        .onChange(of: page) { paging = true; bump += 1 }
        .task(id: bump) {
            guard paging else { return }
            try? await Task.sleep(for: .seconds(Self.dotsSeconds))
            if !Task.isCancelled { paging = false }
        }
        .accessibilityElement()
        .accessibilityLabel("Search")
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(count > 1 ? "Page \(current + 1) of \(count)" : "")
        .accessibilityHint(count > 1 ? "Swipe up or down to change page." : "")
        .accessibilityAction { openSearch() }
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: withAnimation { page = min(count - 1, current + 1) }
            case .decrement: withAnimation { page = max(0, current - 1) }
            @unknown default: break
            }
        }
    }

    /// Same rule as the web: a tap on the current dot keeps the page, a tap to
    /// either side moves one page that way.
    private func tap(at x: Double) {
        guard showsDots else { return openSearch() }
        let current = page ?? 0
        let centre = dotPad + dot / 2 + Double(current) * (dot + dotGap)
        let still = dot * 1.2 / 2
        let offset = x - centre
        if abs(offset) <= still {
            bump += 1
            return
        }
        let next = current + (offset > 0 ? 1 : -1)
        guard next >= 0, next < count else { return }
        withAnimation(reduceMotion ? nil : .smooth) { page = next }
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
