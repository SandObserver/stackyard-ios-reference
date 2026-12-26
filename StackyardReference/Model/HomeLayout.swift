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
    /// Cells a widget covers on the phone grid, as columns by rows.
    static func footprint(of item: Item) -> (width: Int, height: Int) {
        guard item.kind == .widget else { return (1, 1) }
        switch item.widgetSize {
        case .small: return (2, 2)
        case .medium: return (4, 2)
        case .large: return (4, 4)
        case .xlarge: return (4, 6)
        }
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
