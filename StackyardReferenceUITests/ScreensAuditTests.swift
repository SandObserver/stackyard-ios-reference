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
            app.tabBars.buttons[tab].tap()
            try check(app, name: tab)
        }

        app.tabBars.buttons["General"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Docker Socket'")).firstMatch.tap()
        try check(app, name: "Docker")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.tabBars.buttons["Dashboard"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Grafana'")).firstMatch.tap()
        try check(app, name: "Editor")
        app.buttons["Cancel"].tap()

        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Media'")).firstMatch.tap()
        try check(app, name: "Folder")

        XCTAssert(issues.isEmpty, "Accessibility audit issues:\n" + issues.joined(separator: "\n"))
    }

    @MainActor
    private func check(_ app: XCUIApplication, name: String) throws {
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
