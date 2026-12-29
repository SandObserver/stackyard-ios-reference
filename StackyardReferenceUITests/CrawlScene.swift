import XCTest

/// The `crawl` scene: opens every control in Settings, every level deep, and
/// saves a still and the element tree for each state it reaches.
///
/// It reads the screen from frozen snapshots and taps by position. A live
/// element looked up after the screen changed fails the whole run.
///
/// It never taps a control whose label matches `skipped`. Those save, delete,
/// sign out, or leave the app.
extension CaptureTests {
    private static let skipped = try! NSRegularExpression(
        pattern: "delete|remove|reset|sign out|log out|import|export|save|clear|forget|disconnect|erase|discard|restore|share|documentation|report|source code|support|update to|privacy|license|unsplash|github|website|open in|try the demo|connect to|sign in|^close$",
        options: [.caseInsensitive]
    )
    private static let maxDepth = 3
    private static let tabs = ["General", "Display", "Dashboard", "About"]

    struct Node: Hashable {
        let type: XCUIElement.ElementType
        let label: String
        let frame: CGRect

        var key: String { "\(type.rawValue)|\(label)" }
        /// A switch row reports the whole row. Only the switch itself flips it.
        var center: CGPoint {
            type == .switch && frame.width > 100 ? CGPoint(x: frame.maxX - 52, y: frame.midY) : CGPoint(x: frame.midX, y: frame.midY)
        }
    }

    @MainActor
    func crawl(_ app: XCUIApplication) {
        openSettingsForCrawl(app)
        for tab in Self.tabs {
            tapTabByPoint(app, tab)
            var path = [tab]
            let start = signature(app)
            capture(app, path)
            var seen = Set<String>()
            for scroll in 0..<8 {
                if scroll > 0 {
                    let before = signature(app)
                    scrollDown(app)
                    if signature(app) == before { break }
                    path = [tab, "scroll\(scroll)"]
                    capture(app, path)
                }
                let base = signature(app)
                for node in candidates(app) where seen.insert(node.key).inserted {
                    let ok = explore(app, node, path: path, depth: 1, home: base)
                    if !ok {
                        relaunchToTab(app, tab)
                        for _ in 0..<scroll { scrollDown(app) }
                    }
                }
            }
            scrollToTop(app)
            _ = start
        }
    }

    /// Opens what `node` leads to and everything inside it. Returns false
    /// when the screen could not be put back to `home`.
    @MainActor
    private func explore(_ app: XCUIApplication, _ node: Node, path: [String], depth: Int, home: Set<String>) -> Bool {
        let here = path + [node.label.isEmpty ? "\(node.type.rawValue)" : node.label]
        switch node.type {
        case .switch:
            tap(app, node.center)
            capture(app, here + ["flipped"])
            tap(app, node.center)
            pause(0.5)
            return signature(app) == home || restore(app, to: home)
        case .slider:
            drag(app, from: node.center, to: CGPoint(x: node.frame.minX - 30, y: node.frame.midY))
            capture(app, here + ["min-overshoot"])
            drag(app, from: CGPoint(x: node.frame.minX + 4, y: node.frame.midY), to: CGPoint(x: node.frame.maxX + 30, y: node.frame.midY))
            capture(app, here + ["max-overshoot"])
            drag(app, from: CGPoint(x: node.frame.maxX - 4, y: node.frame.midY), to: node.center)
            return true
        default:
            break
        }
        tap(app, node.center)
        let opened = signature(app)
        guard opened != home else { return true }
        capture(app, here)
        if depth < Self.maxDepth, !keyboardShown(app) {
            var seen = Set<String>()
            for child in candidates(app) where !home.contains(child.key) && seen.insert(child.key).inserted {
                if !explore(app, child, path: here, depth: depth + 1, home: opened) { return false }
            }
        }
        return restore(app, to: home)
    }

    // MARK: Reading the screen

    @MainActor
    func elements(_ app: XCUIApplication) -> [XCUIElementSnapshot] {
        guard let root = try? app.snapshot() else { return [] }
        var out: [XCUIElementSnapshot] = []
        var stack: [XCUIElementSnapshot] = [root]
        while let next = stack.popLast() {
            out.append(next)
            stack.append(contentsOf: next.children)
        }
        return out
    }

    /// The app's frame from a frozen snapshot. A live window query times out
    /// on slow simulators and fails the whole run.
    @MainActor
    func screen(_ app: XCUIApplication) -> CGRect {
        (try? app.snapshot())?.frame ?? CGRect(x: 0, y: 0, width: 393, height: 852)
    }

    @MainActor
    func crawlSignature(_ app: XCUIApplication) -> Set<String> {
        signature(app)
    }

    @MainActor
    private func signature(_ app: XCUIApplication) -> Set<String> {
        let window = screen(app)
        let kinds: Set<XCUIElement.ElementType> = [.button, .cell, .navigationBar, .switch, .slider, .textField, .secureTextField, .menuItem, .alert, .sheet, .keyboard, .popover]
        return Set(elements(app).filter { kinds.contains($0.elementType) && window.intersects($0.frame) && $0.frame.width > 0 }
            .map { "\($0.elementType.rawValue)|\($0.label)" })
    }

    @MainActor
    func candidates(_ app: XCUIApplication) -> [Node] {
        let all = elements(app)
        let window = screen(app)
        let tabBar = all.first { $0.elementType == .tabBar }?.frame
        let keyboard = all.first { $0.elementType == .keyboard }?.frame
        let kinds: Set<XCUIElement.ElementType> = [.button, .cell, .switch, .slider, .textField, .secureTextField, .menuItem, .popUpButton, .menuButton, .stepper, .colorWell, .segmentedControl]
        var nodes: [Node] = []
        for element in all where kinds.contains(element.elementType) && element.isEnabled {
            let frame = element.frame
            guard frame.width >= 20, frame.height >= 20, window.contains(CGPoint(x: frame.midX, y: frame.midY)) else { continue }
            if let tabBar, tabBar.contains(CGPoint(x: frame.midX, y: frame.midY)) { continue }
            if let keyboard, keyboard.intersects(frame) { continue }
            let label = element.label
            if Self.skipped.firstMatch(in: label, range: NSRange(label.startIndex..., in: label)) != nil { continue }
            if Self.tabs.contains(label), element.elementType == .button, frame.height <= 60 { continue }
            let node = Node(type: element.elementType, label: label, frame: frame)
            if nodes.contains(where: { $0.label == label && ($0.frame.contains(frame) || frame.contains($0.frame)) }) { continue }
            nodes.append(node)
        }
        return nodes.sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }
    }

    @MainActor
    private func keyboardShown(_ app: XCUIApplication) -> Bool {
        elements(app).contains { $0.elementType == .keyboard && $0.frame.height > 0 }
    }

    // MARK: Acting

    @MainActor
    func tap(_ app: XCUIApplication, _ point: CGPoint) {
        absolute(app, point).tap()
        pause(0.9)
    }

    @MainActor
    func drag(_ app: XCUIApplication, from: CGPoint, to: CGPoint) {
        absolute(app, from).press(forDuration: 0.1, thenDragTo: absolute(app, to), withVelocity: .slow, thenHoldForDuration: 0.3)
        pause(0.6)
    }

    @MainActor
    func absolute(_ app: XCUIApplication, _ point: CGPoint) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y))
    }

    /// Puts the screen back to `home`: dismiss a menu, go back, cancel, or
    /// pull a sheet down.
    @MainActor
    func restore(_ app: XCUIApplication, to home: Set<String>) -> Bool {
        for _ in 0..<4 {
            if signature(app) == home { return true }
            let all = elements(app)
            let window = screen(app)
            if let dismiss = all.first(where: { $0.identifier == "PopoverDismissRegion" && $0.frame.width > 0 }) {
                tap(app, CGPoint(x: dismiss.frame.minX + 8, y: dismiss.frame.minY + 8))
                continue
            }
            if all.contains(where: { $0.elementType == .menuItem || $0.elementType == .menu }) {
                tap(app, CGPoint(x: window.width - 12, y: window.height * 0.04))
                continue
            }
            if keyboardShown(app) {
                absolute(app, CGPoint(x: window.width / 2, y: window.height * 0.3)).press(forDuration: 0.05, thenDragTo: absolute(app, CGPoint(x: window.width / 2, y: window.height * 0.6)))
                pause(0.6)
            }
            let named = ["Cancel", "Close", "Done", "Back"]
            if let alert = all.first(where: { $0.elementType == .alert }),
               let button = alert.children.flatMap(\.children).first(where: { $0.elementType == .button && named.contains($0.label) }) ?? descendants(alert).first(where: { $0.elementType == .button && $0.label == "Cancel" }) {
                tap(app, CGPoint(x: button.frame.midX, y: button.frame.midY))
                continue
            }
            let bars = all.filter { $0.elementType == .navigationBar && window.intersects($0.frame) }
            let barButtons = bars.flatMap { descendants($0) }.filter { $0.elementType == .button && $0.frame.width > 0 }
            if let back = barButtons.first(where: { named.contains($0.label) }) ?? barButtons.first(where: { $0.frame.minX < 70 && $0.label != "Close" && !$0.label.isEmpty }) {
                tap(app, CGPoint(x: back.frame.midX, y: back.frame.midY))
                continue
            }
            if let button = all.first(where: { $0.elementType == .button && ["Cancel", "Close"].contains($0.label) && $0.frame.width > 0 }) {
                tap(app, CGPoint(x: button.frame.midX, y: button.frame.midY))
                continue
            }
            absolute(app, CGPoint(x: window.width / 2, y: window.height * 0.12)).press(forDuration: 0.05, thenDragTo: absolute(app, CGPoint(x: window.width / 2, y: window.height * 0.95)), withVelocity: .fast, thenHoldForDuration: 0)
            pause(0.9)
        }
        return signature(app) == home
    }

    private func descendants(_ root: XCUIElementSnapshot) -> [XCUIElementSnapshot] {
        var out: [XCUIElementSnapshot] = []
        var stack = root.children
        while let next = stack.popLast() {
            out.append(next)
            stack.append(contentsOf: next.children)
        }
        return out
    }

    @MainActor
    func scrollDown(_ app: XCUIApplication) {
        let window = screen(app)
        absolute(app, CGPoint(x: window.width * 0.5, y: window.height * 0.7)).press(forDuration: 0.05, thenDragTo: absolute(app, CGPoint(x: window.width * 0.5, y: window.height * 0.3)), withVelocity: .slow, thenHoldForDuration: 0.2)
        pause(0.8)
    }

    @MainActor
    func scrollToTop(_ app: XCUIApplication) {
        let window = screen(app)
        for _ in 0..<6 {
            absolute(app, CGPoint(x: window.width * 0.5, y: window.height * 0.3)).press(forDuration: 0.05, thenDragTo: absolute(app, CGPoint(x: window.width * 0.5, y: window.height * 0.85)), withVelocity: .fast, thenHoldForDuration: 0)
        }
        pause(0.6)
    }

    @MainActor
    func tapTabByPoint(_ app: XCUIApplication, _ tab: String) {
        let button = elements(app).first { $0.elementType == .button && $0.label == tab && $0.frame.width > 20 && $0.frame.height <= 60 }
        if let button { tap(app, CGPoint(x: button.frame.midX, y: button.frame.midY)) }
        pause(0.6)
    }

    @MainActor
    func openSettingsForCrawl(_ app: XCUIApplication) {
        let window = screen(app)
        for _ in 0..<4 {
            if let tile = elements(app).first(where: { $0.elementType == .button && $0.label == "Settings" && $0.frame.width > 20 && window.contains($0.frame) }) {
                tap(app, CGPoint(x: tile.frame.midX, y: tile.frame.midY))
                pause(0.8)
                return
            }
            absolute(app, CGPoint(x: window.width * 0.2, y: window.height * 0.4)).press(forDuration: 0.05, thenDragTo: absolute(app, CGPoint(x: window.width * 0.8, y: window.height * 0.4)))
            pause(0.8)
        }
        XCTFail("No Settings tile on screen")
    }

    @MainActor
    private func relaunchToTab(_ app: XCUIApplication, _ tab: String) {
        app.terminate()
        app.launch()
        pause(2)
        openSettingsForCrawl(app)
        tapTabByPoint(app, tab)
    }

    @MainActor private static var crawlCount = 0

    @MainActor
    private func capture(_ app: XCUIApplication, _ path: [String]) {
        Self.crawlCount += 1
        let name = path.map { part in
            String(part.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }.prefix(28))
        }.joined(separator: "~")
        saveStill(app, String(format: "%04d", Self.crawlCount) + "-" + name)
    }
}
