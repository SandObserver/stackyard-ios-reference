import XCTest

/// Drives capture scenes. Runs only when the test runner gets SY_CAPTURE_SCENE:
/// one name, a comma list, or `all`. SY_CAPTURE_ORIENTATION is portrait,
/// landscape or both. SY_CAPTURE_APPEARANCE is light or dark and overrides the
/// app's Display Mode for that launch only.
///
/// By default the app records its own screen, one recording per scene and
/// orientation. Recording pins the app to the orientation it launched in, so
/// the device turns before each launch. With SY_CAPTURE_RECORDER=simulator the
/// app does not record and the simulator's own recording is used instead.
///
/// Scenes only read. They never save a change to the server.
///
/// Each step prints `CAPTURE-MARK <Unix time> <scene> <step>` and saves a
/// screenshot and the element tree.
/// XCTest waits for the app to have no running animation before each event.
/// Live status dots loop forever, so every step waited the full timeout.
/// Scenes time their own pauses instead.
private enum Quiescence {
    static func skip() {
        guard let process = NSClassFromString("XCUIApplicationProcess") else { return }
        let twoFlags: @convention(block) (AnyObject, Bool, Bool) -> Void = { _, _, _ in }
        let oneFlag: @convention(block) (AnyObject, Bool) -> Void = { _, _ in }
        let targets: [(String, Any)] = [
            ("waitForQuiescenceIncludingAnimationsIdle:isPreEvent:", twoFlags),
            ("waitForQuiescenceIncludingAnimationsIdle:", oneFlag),
        ]
        for (name, block) in targets {
            guard let method = class_getInstanceMethod(process, NSSelectorFromString(name)) else { continue }
            method_setImplementation(method, imp_implementationWithBlock(block))
        }
    }
}

final class CaptureTests: XCTestCase {
    private typealias Run = @MainActor (CaptureTests, XCUIApplication) -> Void

    /// `all` runs the scenes with `inAll` set.
    private static let scenes: [(name: String, inAll: Bool, run: Run)] = [
        ("home-pages", true, { $0.homePages($1) }),
        ("home-page-swipe", true, { $0.homePageSwipe($1) }),
        ("home-pill", true, { $0.homePill($1) }),
        ("home-search", true, { $0.homeSearch($1) }),
        ("home-folder", true, { $0.homeFolder($1) }),
        ("settings-open-close", true, { $0.settingsOpenClose($1) }),
        ("tabbar", true, { $0.tabBar($1) }),
        ("settings-general", true, { $0.settingsGeneral($1) }),
        ("settings-display", true, { $0.settingsDisplay($1) }),
        ("settings-dashboard-list", true, { $0.settingsDashboardList($1) }),
        ("settings-dashboard-rows", true, { $0.settingsDashboardRows($1) }),
        ("editor-app", true, { $0.editorApp($1) }),
        ("settings-about", true, { $0.settingsAbout($1) }),
        ("ipad-admin", false, { $0.iPadAdmin($1) }),
        ("docs", false, { $0.docsPreview($1) }),
        ("crawl", false, { $0.crawl($1) }),
        ("motion-controls", false, { $0.motionControls($1) }),
    ]

    private var scene = ""
    private var inApp = true
    private var appearance = ""

    @MainActor
    func testScene() throws {
        let environment = ProcessInfo.processInfo.environment
        let asked = environment["SY_CAPTURE_SCENE"] ?? ""
        guard !asked.isEmpty else { throw XCTSkip("No capture scene") }
        let names = asked == "all"
            ? Self.scenes.filter(\.inAll).map(\.name)
            : asked.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let unknown = names.filter { name in !Self.scenes.contains { $0.name == name } }
        XCTAssert(unknown.isEmpty, "Unknown scenes \(unknown)")
        let orientations: [Bool] = switch environment["SY_CAPTURE_ORIENTATION"] {
        case "landscape": [true]
        case "both": [false, true]
        default: [false]
        }
        inApp = environment["SY_CAPTURE_RECORDER"] != "simulator"
        appearance = environment["SY_CAPTURE_APPEARANCE"] ?? ""
        Quiescence.skip()
        continueAfterFailure = true
        defer { XCUIDevice.shared.orientation = .portrait }

        for landscape in orientations {
            for entry in Self.scenes where names.contains(entry.name) {
                scene = "\(entry.name)-\(landscape ? "landscape" : "portrait")" + (appearance.isEmpty ? "" : "-\(appearance)")
                XCTContext.runActivity(named: scene) { _ in
                    run(entry.run, landscape: landscape)
                }
            }
        }
    }

    @MainActor
    private func run(_ body: Run, landscape: Bool) {
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        if !appearance.isEmpty { app.launchArguments += ["-displayMode", appearance] }
        if inApp {
            app.launchEnvironment["SY_CAPTURE"] = scene
            app.launchEnvironment["SY_CAPTURE_SECONDS"] = "90"
        }
        mark("launch")
        app.launch()
        if inApp { allowRecording() }
        openHome(app)
        let window = app.windows.firstMatch.frame
        print("CAPTURE-WINDOW \(scene) \(window.width)x\(window.height)")
        XCTAssertEqual(window.width > window.height, landscape, "App did not launch in the requested orientation")
        pause(0.8)

        body(self, app)
        pause(0.8)
        mark("end")

        guard inApp else { return }
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName("com.sandobserver.stackyardreference.capture.stop" as CFString), nil, nil, true
        )
        let finished = app.descendants(matching: .any)["CaptureFinished"]
        XCTAssert(finished.waitForExistence(timeout: 20), "Recording did not finish writing")
    }

    // MARK: Scenes

    @MainActor
    private func homePages(_ app: XCUIApplication) {
        let count = pageCount(app)
        snapshot(app, "page-1")
        for page in stride(from: 2, through: count, by: 1) {
            app.swipeLeft()
            pause(1.2)
            snapshot(app, "page-\(page)")
        }
        for _ in 1..<max(count, 1) { app.swipeRight(velocity: .fast) }
    }

    @MainActor
    private func homePageSwipe(_ app: XCUIApplication) {
        let window = app.windows.firstMatch
        let right = window.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.45))
        let middle = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        let left = window.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.45))
        right.press(forDuration: 0.05, thenDragTo: middle, withVelocity: .slow, thenHoldForDuration: 0)
        pause(1)
        right.press(forDuration: 0.05, thenDragTo: left, withVelocity: .slow, thenHoldForDuration: 0)
        pause(1)
        app.swipeLeft(velocity: .fast)
        pause(1)
        app.swipeRight(velocity: .fast)
        pause(0.6)
        app.swipeRight(velocity: .fast)
        pause(1)
        left.press(forDuration: 0.05, thenDragTo: middle, withVelocity: .slow, thenHoldForDuration: 0)
        pause(1)
    }

    @MainActor
    private func homePill(_ app: XCUIApplication) {
        let pill = searchPill(app)
        for _ in 1..<max(pageCount(app), 2) {
            pill.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            pause(1)
        }
        snapshot(app, "last-page")
        pill.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        pause(1)
        pill.press(forDuration: 1)
        pause(1)
    }

    @MainActor
    private func homeSearch(_ app: XCUIApplication) {
        searchPill(app).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        pause(1.5)
        snapshot(app, "open")
        for letter in ["p", "l", "e"] {
            type(app, letter)
            pause(0.6)
        }
        snapshot(app, "results")
        type(app, "zzz")
        pause(1.2)
        snapshot(app, "no-results")
        tapIfPresent(app.buttons["Close"].firstMatch)
        pause(1)
    }

    @MainActor
    private func homeFolder(_ app: XCUIApplication) {
        guard let found = visibleFolder(app) else { return XCTFail("No folder on any page") }
        let folder = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: found.frame.midX, dy: found.frame.midY))
        folder.tap()
        pause(1.5)
        snapshot(app, "open")
        closeFolder(app)
        pause(1.5)
        folder.tap()
        pause(0.12)
        closeFolder(app)
        pause(0.5)
        folder.tap()
        pause(1)
        closeFolder(app)
        pause(1)
    }

    @MainActor
    private func settingsOpenClose(_ app: XCUIApplication) {
        openSettings(app)
        tapIfPresent(app.buttons["Close"].firstMatch)
        pause(1.5)
        openSettings(app)
        let top = point(app, x: 0.5, y: 0.1)
        top.press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: 0, dy: 150)), withVelocity: .slow, thenHoldForDuration: 0)
        pause(1.2)
        top.press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: 0, dy: 600)), withVelocity: .fast, thenHoldForDuration: 0)
        pause(1.5)
        snapshot(app, "closed")
    }

    @MainActor
    private func tabBar(_ app: XCUIApplication) {
        openSettings(app)
        tapTabs(app, ["Display", "Dashboard", "About", "General"])
        scrollThrough(app, "general")
    }

    @MainActor
    private func settingsGeneral(_ app: XCUIApplication) {
        openSettings(app)
        tapTab(app, "General")
        openMenuAndDismiss(app, row: "Language", step: "language-menu")
        scrollThrough(app, "general")
    }

    @MainActor
    private func settingsDisplay(_ app: XCUIApplication) {
        openSettings(app)
        tapTab(app, "Display")
        snapshot(app, "display")
        openMenuAndDismiss(app, row: "Display Mode", step: "display-mode-menu")
        openMenuAndDismiss(app, row: "Icons & Widgets", step: "icons-menu")
        scrollThrough(app, "display")
    }

    @MainActor
    private func settingsDashboardList(_ app: XCUIApplication) {
        openSettings(app)
        tapTab(app, "Dashboard")
        let field = app.searchFields.firstMatch
        guard field.waitForExistence(timeout: 3) else { return XCTFail("No search field") }
        field.tap()
        pause(1)
        snapshot(app, "search-focused")
        type(app, "a")
        pause(1)
        snapshot(app, "search-a")
        type(app, "zzz")
        pause(1)
        snapshot(app, "no-matches")
        tapIfPresent(app.buttons["Cancel"].firstMatch)
        pause(1)
        scrollThrough(app, "dashboard")
    }

    @MainActor
    private func settingsDashboardRows(_ app: XCUIApplication) {
        openSettings(app)
        tapTab(app, "Dashboard")
        guard let row = firstAppRow(app) else { return XCTFail("No app row") }
        row.swipeLeft()
        pause(1.2)
        snapshot(app, "swipe-left")
        tapTitle(app)
        pause(1)
        row.swipeRight()
        pause(1.2)
        snapshot(app, "swipe-right")
        tapTitle(app)
        pause(1)
        row.press(forDuration: 1.2)
        pause(1)
        snapshot(app, "context-menu")
        point(app, x: 0.5, y: 0.93).tap()
        pause(1)
    }

    @MainActor
    private func editorApp(_ app: XCUIApplication) {
        openSettings(app)
        tapTab(app, "Dashboard")
        guard let row = firstAppRow(app) else { return XCTFail("No app row") }
        row.tap()
        pause(1.5)
        snapshot(app, "editor")
        scrollThrough(app, "editor")
        tapIfPresent(app.buttons["Cancel"].firstMatch)
        pause(1.5)
    }

    /// The wide layout: the tab bar, the editor pushed over the Dashboard list,
    /// a screen pushed from it, the Add New menu and the new-item form sheet.
    @MainActor
    private func iPadAdmin(_ app: XCUIApplication) {
        openSettings(app)
        tapTab(app, "General")
        snapshot(app, "general")
        tapTab(app, "Display")
        snapshot(app, "display")
        tapTab(app, "Dashboard")
        pause(1)
        snapshot(app, "dashboard")
        guard let row = firstAppRow(app) else { return XCTFail("No app row") }
        row.tap()
        pause(1.5)
        snapshot(app, "editor")
        let live = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Live Activity'")).firstMatch
        if live.waitForExistence(timeout: 3) {
            if !live.isHittable { app.swipeUp() }
            live.tap()
            pause(1.5)
            snapshot(app, "live-activity")
            tapIfPresent(app.navigationBars.buttons.element(boundBy: 0))
            pause(1.2)
        }
        tapIfPresent(app.navigationBars.buttons.element(boundBy: 0))
        pause(1.2)
        snapshot(app, "back-to-list")
        let add = app.buttons["Add New"].firstMatch
        if add.waitForExistence(timeout: 3) {
            add.tap()
            pause(1.2)
            snapshot(app, "add-menu")
            tapIfPresent(app.buttons.matching(NSPredicate(format: "label == 'App'")).firstMatch)
            pause(1.5)
            snapshot(app, "new-app-sheet")
            tapIfPresent(app.buttons["Cancel"].firstMatch)
            pause(1.2)
        }
        let folder = app.cells.allElementsBoundByIndex.first { cell in
            cell.frame.width > 100 && cell.staticTexts.matching(NSPredicate(format: "label ENDSWITH ' apps' OR label ENDSWITH ' app'")).count > 0
        }
        if let folder {
            folder.tap()
            pause(1.5)
            snapshot(app, "folder")
        }
    }

    @MainActor
    private func settingsAbout(_ app: XCUIApplication) {
        openSettings(app)
        tapTab(app, "About")
        snapshot(app, "about")
        let version = app.cells.containing(NSPredicate(format: "label BEGINSWITH 'Version'")).firstMatch
        if version.exists {
            version.tap()
            pause(1)
            snapshot(app, "version-released")
            version.tap()
            pause(1)
        }
        scrollThrough(app, "about")
    }

    @MainActor
    private func docsPreview(_ app: XCUIApplication) {
        openSettings(app)
        tapTabs(app, ["About"])
        app.buttons["Docs Preview"].tap()
        pause(1.5)
        snapshot(app, "Docs-Home")
        app.staticTexts["Show status badges"].firstMatch.tap()
        pause(1.5)
        for (name, button) in [("B", "B: Reading"), ("A", "A: Cards")] {
            app.buttons[button].tap()
            pause(1)
            for step in 1...3 {
                snapshot(app, "\(name)-\(step)")
                app.swipeUp()
                pause(0.6)
            }
        }
        app.buttons["On This Page"].tap()
        pause(1)
        snapshot(app, "On-This-Page")
    }

    // MARK: Helpers

    @MainActor
    func pause(_ seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }

    func markStep(_ step: String) {
        mark(step)
    }

    private func mark(_ step: String) {
        print("CAPTURE-MARK \(Date().timeIntervalSince1970) \(scene) \(step)")
    }

    /// Taps Allow on the one-time screen recording alert.
    @MainActor
    private func allowRecording() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = springboard.alerts.firstMatch
        guard alert.waitForExistence(timeout: 2) else { return }
        let allow = alert.buttons.allElementsBoundByIndex.first { button in
            let label = button.label.lowercased()
            return !label.contains("don") && (label.contains("allow") || label.contains("record"))
        }
        allow?.tap()
    }

    /// A fresh install opens on the Connect screen. The demo has the same Settings.
    @MainActor
    private func openHome(_ app: XCUIApplication) {
        let settings = app.buttons["Settings"].firstMatch
        let demo = app.buttons["Try the Demo"]
        let deadline = Date().addingTimeInterval(10)
        while !settings.exists, !demo.exists, Date() < deadline { pause(0.2) }
        if !settings.exists, demo.exists {
            mark("demo")
            demo.tap()
        }
        XCTAssert(settings.waitForExistence(timeout: 10))
    }

    @MainActor
    private func searchPill(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Search' AND value BEGINSWITH 'Page'")).firstMatch
    }

    @MainActor
    private func pageCount(_ app: XCUIApplication) -> Int {
        let value = searchPill(app).value as? String ?? ""
        return Int(value.split(separator: " ").last ?? "") ?? 1
    }

    @MainActor
    private func visibleFolder(_ app: XCUIApplication) -> XCUIElement? {
        let screen = app.windows.firstMatch.frame
        for _ in 0..<6 {
            let folders = app.buttons.matching(NSPredicate(format: "value ENDSWITH ' apps'")).allElementsBoundByIndex
            if let folder = folders.first(where: { screen.contains($0.frame) && $0.frame.width > 20 }) { return folder }
            app.swipeLeft()
            pause(0.8)
        }
        return nil
    }

    @MainActor
    private func closeFolder(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.04)).tap()
    }

    @MainActor
    private func openSettings(_ app: XCUIApplication) {
        let screen = app.windows.firstMatch.frame
        func tile() -> XCUIElement? {
            app.buttons.matching(identifier: "Settings").allElementsBoundByIndex.first { button in
                let frame = button.frame
                return frame.width > 20 && screen.contains(frame)
            }
        }
        for _ in 0..<4 where tile() == nil { app.swipeRight() }
        guard let settings = tile() else { return XCTFail("No Settings tile on screen") }
        settings.tap()
        XCTAssert(app.descendants(matching: .any)["General"].firstMatch.waitForExistence(timeout: 5))
        pause(1)
        snapshot(app, "settings")
    }

    @MainActor
    private func tapTab(_ app: XCUIApplication, _ tab: String) {
        let candidates = [app.tabBars.buttons[tab], app.buttons[tab].firstMatch, app.cells[tab].firstMatch, app.staticTexts[tab].firstMatch]
        (candidates.first { $0.exists && $0.isHittable } ?? candidates[1]).tap()
        pause(1.2)
    }

    @MainActor
    private func tapTabs(_ app: XCUIApplication, _ tabs: [String]) {
        for tab in tabs {
            tapTab(app, tab)
            snapshot(app, tab)
        }
    }

    @MainActor
    private func tapTitle(_ app: XCUIApplication) {
        point(app, x: 0.5, y: 0.08).tap()
    }

    /// Types only when a keyboard is up. A failed typeText ends the whole batch.
    @MainActor
    private func type(_ app: XCUIApplication, _ text: String) {
        guard app.keyboards.firstMatch.waitForExistence(timeout: 2) else {
            return XCTFail("No keyboard for \(text)")
        }
        app.typeText(text)
    }

    @MainActor
    private func tapIfPresent(_ element: XCUIElement) {
        if element.waitForExistence(timeout: 2), element.isHittable { element.tap() }
    }

    @MainActor
    private func openMenuAndDismiss(_ app: XCUIApplication, row: String, step: String) {
        let cell = app.cells.containing(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch
        let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch
        let target = cell.exists ? cell : button
        guard target.exists else { return XCTFail("No \(row) row") }
        target.tap()
        pause(1)
        snapshot(app, step)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.06)).tap()
        pause(1)
    }

    /// A point in the window. Gestures go through points, because an element
    /// looked up again after the screen changed fails the whole run.
    @MainActor
    private func point(_ app: XCUIApplication, x: CGFloat, y: CGFloat) -> XCUICoordinate {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    @MainActor
    private func scrollThrough(_ app: XCUIApplication, _ name: String) {
        let low = point(app, x: 0.5, y: 0.75), high = point(app, x: 0.5, y: 0.3)
        for _ in 0..<3 {
            low.press(forDuration: 0.05, thenDragTo: high, withVelocity: .default, thenHoldForDuration: 0)
            pause(0.3)
        }
        pause(0.8)
        snapshot(app, "\(name)-bottom")
        for _ in 0..<3 {
            high.press(forDuration: 0.05, thenDragTo: low, withVelocity: .fast, thenHoldForDuration: 0)
            pause(0.2)
        }
        pause(0.8)
    }

    /// The first row with a server address, so an app and not a widget or folder.
    @MainActor
    private func firstAppRow(_ app: XCUIApplication) -> XCUIElement? {
        let screen = app.windows.firstMatch.frame
        return app.cells.allElementsBoundByIndex.first { cell in
            cell.frame.width > 100 && screen.contains(cell.frame)
                && cell.staticTexts.matching(NSPredicate(format: "label CONTAINS '.'")).count > 0
        }
    }

    /// Saves a full-resolution screenshot and the element tree with frames in points.
    @MainActor
    func saveStill(_ app: XCUIApplication, _ step: String) {
        snapshot(app, step)
    }

    private func snapshot(_ app: XCUIApplication, _ step: String) {
        mark(step)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "\(scene)__\(step).png"
        shot.lifetime = .keepAlways
        add(shot)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = "\(scene)__\(step).txt"
        tree.lifetime = .keepAlways
        add(tree)
    }
}
