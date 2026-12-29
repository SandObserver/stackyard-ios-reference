import SwiftUI
import UIKit

/// The Home Screen quick actions on the app's icon.
enum QuickAction: String, CaseIterable {
    case search, settings

    private var title: String {
        switch self {
        case .search: String(localized: "Search")
        case .settings: String(localized: "Settings")
        }
    }

    private var symbol: String {
        switch self {
        case .search: "sy-search"
        case .settings: "sy-general"
        }
    }

    private var shortcut: UIApplicationShortcutItem {
        UIApplicationShortcutItem(
            type: rawValue,
            localizedTitle: title,
            localizedSubtitle: nil,
            icon: UIApplicationShortcutIcon(templateImageName: symbol)
        )
    }

    /// Shows the actions in the app's language while a dashboard is open.
    static func publish(connected: Bool) {
        UIApplication.shared.shortcutItems = connected ? allCases.map(\.shortcut) : []
    }
}

/// Holds the quick action the app was opened with until a screen takes it.
@Observable final class QuickActionInbox {
    static let shared = QuickActionInbox()
    var pending: QuickAction?
    /// Set once Settings is closed. Home presents nothing while it closes.
    var forHome: QuickAction?

    func take(_ item: UIApplicationShortcutItem) -> Bool {
        guard let action = QuickAction(rawValue: item.type) else { return false }
        pending = action
        return true
    }
}

final class QuickActionAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = QuickActionSceneDelegate.self
        return configuration
    }
}

final class QuickActionSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let item = connectionOptions.shortcutItem { _ = QuickActionInbox.shared.take(item) }
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        if let scene = scene as? UIWindowScene { CaptureRecorder.startIfAsked(in: scene) }
    }

    func windowScene(
        _ windowScene: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(QuickActionInbox.shared.take(shortcutItem))
    }
}
