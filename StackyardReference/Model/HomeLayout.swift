import Foundation

/// Stackyard's phone home grid: sizes, cell counts and page packing, ported
/// from the web app's mobile metrics so both draw the same grid.
nonisolated struct HomeMetrics: Equatable, Sendable {
    static let baseWidth = 393.0
    static let widestPhone = 430.0
    static let baseHeight = 560.0
    static let baseCellWidth = 91.5
    static let baseCellHeight = 116.8
    static let columnGap = 4.0 / 15.0
    static let dockIcon = 64.0
    static let minColumns = 4
    static let minRows = 6

    let scale: Double
    let sideMargin: Double
    let dockHeight: Double
    let pillHeight: Double
    let pillGap: Double
    let dockZone: Double

    init(width: Double, height: Double, docked: Bool) {
        scale = min(width > Self.widestPhone ? 1 : width / Self.baseWidth, height / Self.baseHeight)
        sideMargin = (18 * scale).rounded()
        dockHeight = docked ? (108 * scale).rounded() : 0
        pillHeight = (30 * scale).rounded()
        pillGap = (10 * scale).rounded()
        dockZone = pillGap + pillHeight + (8 * scale).rounded()
    }

    var rowGap: Double { (sideMargin * 0.5).rounded() }

    /// Columns and rows that fit the grid box. The cell keeps its design size.
    static func cellCount(gridWidth: Double, gridHeight: Double, scale: Double, screenWidth: Double, labels: Bool, tallest: Int) -> (columns: Int, rows: Int) {
        let columns = max(minColumns, Int((gridWidth / (baseCellWidth * scale)).rounded()))
        let wide = screenWidth > widestPhone
        let cellHeight = wide && !labels ? gridWidth / Double(columns) : baseCellHeight * scale
        let rows = max(wide ? tallest : minRows, Int((gridHeight / cellHeight).rounded()))
        return (columns, rows)
    }
}

nonisolated struct HomePlacement: Identifiable, Equatable, Sendable {
    let id: String
    let column: Int
    let row: Int
    let width: Int
    let height: Int
}

nonisolated enum HomeLayout {
    /// A widget's design size in points. Cards keep this shape on the phone.
    static func design(of size: WidgetSize) -> (width: Double, height: Double) {
        switch size {
        case .small: (170, 170)
        case .medium: (360, 170)
        case .large: (360, 360)
        case .xlarge: (360, 540)
        }
    }

    /// One column width for the whole grid, narrow enough that every widget
    /// card keeps its design shape inside its rows. Same as gridColumnWidth.
    static func columnWidth(gridWidth: Double, rowHeight: Double, rowGap: Double, columns: Int, sizes: Set<WidgetSize>) -> Double {
        func widthOf(_ n: Int) -> Double { Double(n) + HomeMetrics.columnGap * Double(n - 1) }
        var k = gridWidth / widthOf(columns)
        for size in sizes {
            let span = footprint(of: size)
            let design = design(of: size)
            let cellHeight = rowHeight * Double(span.height) + rowGap * Double(span.height - 1)
            k = min(k, cellHeight * design.width / design.height / widthOf(span.width))
        }
        return max(0, k.rounded(.down))
    }

    static func footprint(of size: WidgetSize) -> (width: Int, height: Int) {
        switch size {
        case .small: (2, 2)
        case .medium: (4, 2)
        case .large: (4, 4)
        case .xlarge: (4, 6)
        }
    }

    /// Cells a widget covers on the phone grid, as columns by rows.
    static func footprint(of item: Item) -> (width: Int, height: Int) {
        guard item.kind == .widget else { return (1, 1) }
        return footprint(of: item.widgetSize)
    }

    /// Places items in order, each in the first free cell that fits, and
    /// starts a new page when one does not fit. Same as Stackyard's packMobile.
    static func pack(_ items: [Item], columns: Int, rows: Int) -> [[HomePlacement]] {
        var pages: [[HomePlacement]] = [[]]
        var taken = Array(repeating: Array(repeating: false, count: columns), count: rows)

        func place(_ id: String, _ width: Int, _ height: Int) -> Bool {
            guard width <= columns, height <= rows else { return false }
            for row in 0...(rows - height) {
                for column in 0...(columns - width) {
                    let free = (row..<row + height).allSatisfy { r in
                        (column..<column + width).allSatisfy { !taken[r][$0] }
                    }
                    guard free else { continue }
                    for r in row..<row + height {
                        for c in column..<column + width { taken[r][c] = true }
                    }
                    pages[pages.count - 1].append(HomePlacement(id: id, column: column, row: row, width: width, height: height))
                    return true
                }
            }
            return false
        }

        for item in items {
            let size = footprint(of: item)
            let width = min(size.width, columns)
            let height = min(size.height, rows)
            if !place(item.id, width, height) {
                pages.append([])
                taken = Array(repeating: Array(repeating: false, count: columns), count: rows)
                _ = place(item.id, width, height)
            }
        }
        let filled = pages.filter { !$0.isEmpty }
        return filled.isEmpty ? [[]] : filled
    }
}

/// The phone Dock's size and place, from the web app's Dock code.
nonisolated struct DockGeometry: Equatable, Sendable {
    let iconSide: Double
    let width: Double
    let height: Double
    let padding: Double
    let spacing: Double
    let bottom: Double
    let corner: Double

    init(metrics: HomeMetrics, screenWidth: Double, iconSize: Double, count: Int) {
        let sc = metrics.scale
        let maxWidth = screenWidth - (18 * sc).rounded()
        iconSide = min(iconSize, (maxWidth - (28 * sc).rounded()) / 4 * 0.85).rounded()
        let fit = min(1, iconSide / (HomeMetrics.dockIcon * sc).rounded())
        padding = (14 * sc * fit).rounded()
        height = (metrics.dockHeight * fit).rounded()
        width = min(maxWidth, ((HomeMetrics.baseWidth - 18) * sc * fit).rounded())
        let spare = width - padding * 2 - Double(count) * iconSide
        spacing = count > 1 ? max(0, min((22 * sc).rounded(), (spare / Double(count - 1)).rounded(.down))) : 0
        bottom = (9 * sc).rounded()
        corner = 41.5 * sc
    }
}

/// The open folder's panel, from the web app's FOLDER_PT sizes.
nonisolated struct FolderGeometry: Equatable, Sendable {
    let boxWidth: Double
    let boxHeight: Double
    let boxLeft: Double
    let boxTop: Double
    let corner: Double
    let iconSide: Double
    let gap: Double
    let topPadding: Double
    let dot: Double
    let dotPitch: Double
    let dotsFromBottom: Double
    let titleSize: Double
    let titleInset: Double
    let titleTop: Double

    init(scale sc: Double, screenWidth: Double, screenHeight: Double, topInset: Double) {
        boxWidth = (298 * sc).rounded()
        boxHeight = (315 * sc).rounded()
        boxLeft = ((screenWidth - boxWidth) / 2).rounded()
        let lift = (62 * sc).rounded()
        boxTop = max((50 * sc).rounded() + lift, ((screenHeight - boxHeight) / 2).rounded())
        corner = (32 * sc).rounded()
        iconSide = (75 * sc).rounded()
        gap = (18 * sc).rounded()
        topPadding = (17.3 * sc).rounded()
        dot = (7 * sc).rounded()
        dotPitch = (17 * sc).rounded()
        dotsFromBottom = (17.7 * sc).rounded()
        titleSize = (28 * sc).rounded()
        titleInset = (25.7 * sc).rounded()
        titleTop = max(topInset, boxTop - lift)
    }
}
