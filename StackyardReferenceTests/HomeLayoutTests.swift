import Testing
@testable import StackyardReference

struct HomeLayoutTests {
    private func app(_ id: String) -> Item {
        var item = Item.new(.app)
        item.raw["id"] = .string(id)
        return item
    }

    private func widget(_ id: String, _ size: WidgetSize) -> Item {
        var item = Item.new(.widget)
        item.raw["id"] = .string(id)
        item.widgetSize = size
        return item
    }

    @Test func `an iPhone 14 Pro gets the 4 by 6 grid`() {
        let metrics = HomeMetrics(width: 393, height: 852, docked: true)
        #expect(metrics.scale == 1)
        let count = HomeMetrics.cellCount(gridWidth: 357, gridHeight: 640, scale: metrics.scale, screenWidth: 393, labels: false, tallest: 2)
        #expect(count.columns == 4)
        #expect(count.rows == 6)
    }

    @Test func `a wide screen gets more columns, not bigger cells`() {
        let count = HomeMetrics.cellCount(gridWidth: 700, gridHeight: 600, scale: 1, screenWidth: 760, labels: false, tallest: 2)
        #expect(count.columns == 8)
    }

    @Test func `apps fill rows left to right`() {
        let pages = HomeLayout.pack((0..<5).map { app("a\($0)") }, columns: 4, rows: 6)
        #expect(pages.count == 1)
        #expect(pages[0][4].row == 1)
        #expect(pages[0][4].column == 0)
    }

    @Test func `a medium widget takes a full row pair`() {
        let pages = HomeLayout.pack([app("a"), widget("w", .medium), app("b")], columns: 4, rows: 6)
        #expect(pages[0][1] == HomePlacement(id: "w", column: 0, row: 1, width: 4, height: 2))
        #expect(pages[0][2].row == 0)
        #expect(pages[0][2].column == 1)
    }

    @Test func `an item that does not fit starts a new page`() {
        let items = (0..<24).map { app("a\($0)") } + [app("last")]
        let pages = HomeLayout.pack(items, columns: 4, rows: 6)
        #expect(pages.count == 2)
        #expect(pages[1].first?.id == "last")
    }

    @Test func `the demo dashboard packs without losing an item`() throws {
        let config = ConfigStore.demo().config
        let pages = HomeLayout.pack(config.pageItems, columns: 4, rows: 6)
        #expect(pages.flatMap { $0 }.count == config.pageItems.count)
    }

    @Test func `the column fills the width when the rows are tall enough`() {
        let width = HomeLayout.columnWidth(gridWidth: 357, rowHeight: 93, rowGap: 9, columns: 4, sizes: [.small, .medium])
        #expect(width == 74)
    }

    @Test func `short rows narrow the column so a small card stays square`() {
        let width = HomeLayout.columnWidth(gridWidth: 357, rowHeight: 60, rowGap: 9, columns: 4, sizes: [.small])
        #expect(width == 56)
    }

    @Test func `the Dock matches the web on an iPhone 14 Pro`() {
        let metrics = HomeMetrics(width: 393, height: 852, docked: true)
        let dock = DockGeometry(metrics: metrics, screenWidth: 393, iconSize: 74, count: 4)
        #expect(dock.iconSide == 74)
        #expect(dock.width == 375)
        #expect(dock.height == 108)
        #expect(dock.padding == 14)
        #expect(dock.spacing == 17)
        #expect(dock.bottom == 9)
    }

    @Test func `the open folder matches the web on an iPhone 14 Pro`() {
        let folder = FolderGeometry(scale: 1, screenWidth: 393, screenHeight: 852, topInset: 59)
        #expect(folder.boxWidth == 298)
        #expect(folder.boxHeight == 315)
        #expect(folder.boxLeft == 48)
        #expect(folder.boxTop == 269)
        #expect(folder.titleTop == 207)
    }
}
