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

        for tab in ["General", "Display", "Dashboard", "About"] {
            tabButton(app, tab).tap()
            try check(app, name: tab)
        }

        tabButton(app, "General").tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Docker Socket'")).firstMatch.tap()
        try check(app, name: "Docker")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        tabButton(app, "Dashboard").tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Jellyfin'")).firstMatch.tap()
        XCTAssert(app.navigationBars["Edit App"].waitForExistence(timeout: 5))
        try check(app, name: "Editor")
        app.buttons["Cancel"].tap()

        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("Media")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Media'")).firstMatch.tap()
        try check(app, name: "Folder")

        XCTAssert(issues.isEmpty, "Accessibility audit issues:\n" + issues.joined(separator: "\n"))
    }

    /// The tab bar button, or the sidebar or top bar button on wide screens.
    @MainActor
    private func tabButton(_ app: XCUIApplication, _ title: String) -> XCUIElement {
        let inBar = app.tabBars.buttons[title]
        return inBar.waitForExistence(timeout: 2) ? inBar : app.buttons[title].firstMatch
    }

    @MainActor
    private func check(_ app: XCUIApplication, name: String) throws {
        Thread.sleep(forTimeInterval: 0.8)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)

        try app.performAccessibilityAudit { issue in
            let element = issue.element.map { "\($0.elementType) \"\($0.label)\"" } ?? "no element"
            self.issues.append("[\(name)] \(issue.compactDescription): \(element)")
            return true
        }
    }
}
