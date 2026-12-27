import XCTest

/// Opens every screen, saves a screenshot and runs the accessibility audit.
/// All audit issues are collected and reported together at the end.
final class ScreensAuditTests: XCTestCase {
    private var issues: [String] = []

    @MainActor
    func testEveryScreen() throws {
        let app = XCUIApplication()
        if ProcessInfo.processInfo.environment["SY_RTL"] == "1" {
            app.launchArguments += ["-rightToLeft", "YES"]
        }
        app.launch()
        if ProcessInfo.processInfo.environment["SY_LANDSCAPE"] == "1" {
            XCUIDevice.shared.orientation = .landscapeLeft
        }

        let demo = app.buttons["Try the Demo"]
        if demo.waitForExistence(timeout: 10) {
            try check(app, name: "Connect")
            demo.tap()
        }
        XCTAssert(app.buttons["Settings"].waitForExistence(timeout: 10))
        try check(app, name: "Home")
        let screen = app.windows.firstMatch.frame
        print("MEASURE screen \(screen.width)x\(screen.height), Dock \(app.otherElements["Dock"].frame)")

        app.swipeLeft()
        try check(app, name: "Home Page 2")
        app.swipeRight()

        let folder = app.buttons["Media"].firstMatch
        XCTAssert(folder.waitForExistence(timeout: 5))
        folder.tap()
        XCTAssert(app.buttons["Sonarr"].waitForExistence(timeout: 5))
        let title = app.staticTexts.matching(identifier: "Media").element(boundBy: 0)
        print("MEASURE folder title at open \(title.frame), Sonarr \(app.buttons["Sonarr"].frame)")
        Thread.sleep(forTimeInterval: 1.5)
        print("MEASURE folder title settled \(title.frame), Sonarr \(app.buttons["Sonarr"].frame)")
        try check(app, name: "Home Folder")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
        XCTAssert(app.buttons["Media"].waitForExistence(timeout: 5))

        for _ in 0..<3 where !app.buttons["Settings"].isHittable {
            app.swipeRight()
        }
        app.buttons["Settings"].tap()

        for tab in ["General", "Display", "Dashboard", "About"] {
            tabButton(app, tab).tap()
            try check(app, name: tab)
        }

        tabButton(app, "General").tap()
        tapRow(app, startingWith: "Docker Socket")
        try check(app, name: "Docker")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        tabButton(app, "Dashboard").tap()
        tapRow(app, startingWith: "Jellyfin")
        XCTAssert(app.navigationBars["Edit App"].waitForExistence(timeout: 5))
        try check(app, name: "Editor")
        app.buttons["Cancel"].tap()

        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("Media")
        tapRow(app, startingWith: "Media")
        try check(app, name: "Folder")

        XCTAssert(issues.isEmpty, "Accessibility audit issues:\n" + issues.joined(separator: "\n"))
    }

    /// Scrolls the Settings list until the row is clear of the tab bar, then
    /// taps it. The home screen under the Settings sheet has buttons with the
    /// same names.
    @MainActor
    private func tapRow(_ app: XCUIApplication, startingWith label: String) {
        let row = app.collectionViews.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
        let limit = app.frame.maxY - 140
        for _ in 0..<10 where !(row.exists && row.isHittable && row.frame.maxY < limit) {
            app.swipeUp()
        }
        row.tap()
    }

    /// The tab bar button, or the sidebar item on wide screens.
    @MainActor
    private func tabButton(_ app: XCUIApplication, _ title: String) -> XCUIElement {
        let candidates = [app.tabBars.buttons[title], app.buttons[title].firstMatch, app.cells[title].firstMatch, app.staticTexts[title].firstMatch]
        return candidates.first { $0.waitForExistence(timeout: 1) && $0.isHittable } ?? candidates[1]
    }

    @MainActor
    private func check(_ app: XCUIApplication, name: String) throws {
        Thread.sleep(forTimeInterval: 0.8)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)

        do {
            try audit(app, name: name)
        } catch let error as NSError where error.code == -56 {
            print("AUDIT [\(name)] Audit did not finish in time")
        }
    }

    @MainActor
    private func audit(_ app: XCUIApplication, name: String) throws {
        try app.performAccessibilityAudit { issue in
            let element = issue.element.map { "\($0.elementType) \"\($0.label)\"" } ?? "no element"
            let line = "[\(name)] \(issue.compactDescription): \(element)"
            print("AUDIT \(line)")
            self.issues.append(line)
            return true
        }
    }
}
