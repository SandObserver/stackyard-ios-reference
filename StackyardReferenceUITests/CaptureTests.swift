import XCTest

/// Drives one capture scene. Runs only when the test runner gets
/// SY_CAPTURE_SCENE. SY_CAPTURE_ORIENTATION is portrait or landscape.
///
/// By default the app records its own screen. Recording pins the app to the
/// orientation it launched in, so the device turns before launch and each
/// orientation is a separate run. With SY_CAPTURE_RECORDER=simulator the app
/// does not record and the simulator's own recording is used instead.
///
/// Each step prints `CAPTURE-MARK <Unix time> <step>` and saves a screenshot
/// and the element tree.
final class CaptureTests: XCTestCase {
    private struct Scene {
        let seconds: Double
        let run: @MainActor (CaptureTests, XCUIApplication) -> Void
    }

    private static let scenes: [String: Scene] = [
        "tabbar": Scene(seconds: 40) { test, app in
            test.openSettings(app)
            test.tapTabs(app, ["Display", "Dashboard", "About", "General"])
        },
    ]

    @MainActor
    func testScene() throws {
        let environment = ProcessInfo.processInfo.environment
        let name = environment["SY_CAPTURE_SCENE"] ?? ""
        guard !name.isEmpty else { throw XCTSkip("No capture scene") }
        let scene = try XCTUnwrap(Self.scenes[name], "Unknown scene \(name)")
        let landscape = environment["SY_CAPTURE_ORIENTATION"] == "landscape"
        let inApp = environment["SY_CAPTURE_RECORDER"] != "simulator"

        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        if inApp {
            app.launchEnvironment["SY_CAPTURE"] = "\(name)-\(landscape ? "landscape" : "portrait")"
            app.launchEnvironment["SY_CAPTURE_SECONDS"] = String(scene.seconds)
        }
        let started = Date()
        mark("launch")
        app.launch()
        if inApp { allowRecording() }
        openHome(app)
        let window = app.windows.firstMatch.frame
        print("CAPTURE-WINDOW \(window.width)x\(window.height)")
        XCTAssertEqual(window.width > window.height, landscape, "App did not launch in the requested orientation")
        Thread.sleep(forTimeInterval: 1)

        mark("scene")
        scene.run(self, app)
        mark("end")

        guard inApp else { return Thread.sleep(forTimeInterval: 2) }
        XCTAssertLessThan(Date().timeIntervalSince(started), scene.seconds - 2, "Scene ran past its recording time")
        let finished = app.descendants(matching: .any)["CaptureFinished"]
        XCTAssert(finished.waitForExistence(timeout: scene.seconds + 20), "Recording did not finish writing")
    }

    private func mark(_ step: String) {
        print("CAPTURE-MARK \(Date().timeIntervalSince1970) \(step)")
    }

    /// A fresh install opens on the Connect screen. The demo has the same Settings.
    @MainActor
    private func openHome(_ app: XCUIApplication) {
        let settings = app.buttons["Settings"].firstMatch
        let demo = app.buttons["Try the Demo"]
        let deadline = Date().addingTimeInterval(10)
        while !settings.exists, !demo.exists, Date() < deadline { Thread.sleep(forTimeInterval: 0.2) }
        if !settings.exists, demo.exists {
            mark("demo")
            demo.tap()
        }
        XCTAssert(settings.waitForExistence(timeout: 10))
    }

    /// Taps Allow on the one-time screen recording alert.
    @MainActor
    private func allowRecording() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = springboard.alerts.firstMatch
        guard alert.waitForExistence(timeout: 4) else { return }
        let allow = alert.buttons.allElementsBoundByIndex.first { button in
            let label = button.label.lowercased()
            return !label.contains("don") && (label.contains("allow") || label.contains("record"))
        }
        allow?.tap()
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
        XCTAssert(app.buttons["General"].firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        snapshot(app, "Settings")
    }

    @MainActor
    private func tapTabs(_ app: XCUIApplication, _ tabs: [String]) {
        for tab in tabs {
            let candidates = [app.tabBars.buttons[tab], app.buttons[tab].firstMatch]
            (candidates.first { $0.exists && $0.isHittable } ?? candidates[1]).tap()
            Thread.sleep(forTimeInterval: 1.5)
            snapshot(app, tab)
        }
    }

    /// Saves a full-resolution screenshot and the element tree with frames in points.
    @MainActor
    private func snapshot(_ app: XCUIApplication, _ step: String) {
        mark(step)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "\(step).png"
        shot.lifetime = .keepAlways
        add(shot)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = "\(step).txt"
        tree.lifetime = .keepAlways
        add(tree)
    }
}
