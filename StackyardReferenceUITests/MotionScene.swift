import XCTest

/// The `motion-controls` scene: one slow, marked pass over each kind of
/// control, for frame-by-frame timing from the recording.
extension CaptureTests {
    @MainActor
    func motionControls(_ app: XCUIApplication) {
        openSettingsForCrawl(app)
        tapTabByPoint(app, "General")
        markStep("general")
        if let toggle = first(app, .switch) {
            markStep("switch-on")
            tap(app, center(toggle))
            pause(0.6)
            markStep("switch-off")
            tap(app, center(toggle))
            pause(0.6)
            markStep("switch-hold")
            absolute(app, center(toggle)).press(forDuration: 0.8)
            pause(0.6)
            tap(app, center(toggle))
            pause(0.6)
        }
        if let row = labelled(app, "Language") {
            markStep("row-hold")
            absolute(app, center(row)).press(forDuration: 0.6, thenDragTo: absolute(app, CGPoint(x: row.frame.midX, y: row.frame.midY + 1)), withVelocity: .slow, thenHoldForDuration: 0.4)
            pause(1.2)
            markStep("menu-dismiss")
            tap(app, CGPoint(x: screen(app).minX + 24, y: screen(app).maxY * 0.62))
            pause(1.0)
        }

        tapTabByPoint(app, "Display")
        markStep("display")
        var sliders = all(app, .slider)
        var scrolls = 0
        while sliders.count < 2, scrolls < 5 {
            scrollDown(app)
            pause(1.5)
            scrolls += 1
            sliders = all(app, .slider)
        }
        pause(1.0)
        sliders = all(app, .slider).filter { $0.frame.minY > 120 && $0.frame.maxY < screen(app).maxY - 110 }
        for (index, slider) in sliders.prefix(3).enumerated() {
            let y = slider.frame.midY
            markStep("slider\(index)-to-min-overshoot")
            drag(app, from: center(slider), to: CGPoint(x: slider.frame.minX - 60, y: y))
            pause(0.8)
            markStep("slider\(index)-to-max-overshoot")
            drag(app, from: CGPoint(x: slider.frame.minX + 18, y: y), to: CGPoint(x: slider.frame.maxX + 60, y: y))
            pause(0.8)
            markStep("slider\(index)-tap-min-end")
            tap(app, CGPoint(x: slider.frame.minX + 4, y: y))
            pause(0.8)
            markStep("slider\(index)-tap-max-end")
            tap(app, CGPoint(x: slider.frame.maxX - 4, y: y))
            pause(0.8)
            markStep("slider\(index)-back-to-middle")
            drag(app, from: CGPoint(x: slider.frame.maxX - 6, y: y), to: center(slider))
            pause(0.8)
        }
        scrollToTop(app)
        if let menu = labelled(app, "Display Mode") {
            let home = signatureForMotion(app)
            markStep("menu-open")
            tap(app, center(menu))
            pause(1)
            markStep("menu-close")
            _ = restore(app, to: home)
            pause(1)
        }

        tapTabByPoint(app, "Dashboard")
        markStep("dashboard")
        if let row = labelled(app, "Komodo") ?? labelled(app, "Plex") {
            let home = signatureForMotion(app)
            markStep("sheet-open")
            tap(app, center(row))
            pause(1.4)
            markStep("sheet-swipe-down")
            let window = screen(app)
            absolute(app, CGPoint(x: window.width / 2, y: window.height * 0.12)).press(forDuration: 0.05, thenDragTo: absolute(app, CGPoint(x: window.width / 2, y: window.height * 0.9)), withVelocity: .slow, thenHoldForDuration: 0)
            pause(1.4)
            _ = restore(app, to: home)
        }

        markStep("tabs-fast")
        for tab in ["General", "Display", "Dashboard", "About", "General"] {
            tapTabByPoint(app, tab)
        }
        pause(0.8)
    }

    /// The first element on screen whose label starts with `text`, any type.
    @MainActor
    private func labelled(_ app: XCUIApplication, _ text: String) -> XCUIElementSnapshot? {
        let window = screen(app)
        return elements(app).filter { $0.label.hasPrefix(text) && $0.frame.width >= 20 && $0.frame.height >= 20 && window.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
            .max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }

    @MainActor
    private func all(_ app: XCUIApplication, _ type: XCUIElement.ElementType) -> [XCUIElementSnapshot] {
        let window = screen(app)
        return elements(app).filter { $0.elementType == type && $0.frame.width >= 20 && window.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
            .sorted { $0.frame.minY < $1.frame.minY }
    }

    @MainActor
    private func first(_ app: XCUIApplication, _ type: XCUIElement.ElementType, where match: (XCUIElementSnapshot) -> Bool = { _ in true }) -> XCUIElementSnapshot? {
        all(app, type).first(where: match)
    }

    private func center(_ element: XCUIElementSnapshot) -> CGPoint {
        if element.elementType == .switch, element.frame.width > 100 {
            return CGPoint(x: element.frame.maxX - 52, y: element.frame.midY)
        }
        return CGPoint(x: element.frame.midX, y: element.frame.midY)
    }

    @MainActor
    private func signatureForMotion(_ app: XCUIApplication) -> Set<String> {
        crawlSignature(app)
    }
}
