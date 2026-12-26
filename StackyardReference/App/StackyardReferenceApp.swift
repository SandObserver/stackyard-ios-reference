import SwiftUI

@main
struct StackyardReferenceApp: App {
    @State private var store = ConfigStore.demo()

    var body: some Scene {
        WindowGroup {
            AppShell()
                .environment(store)
        }
    }
}

/// Applies the device preferences that change the whole app.
struct AppShell: View {
    @Environment(ConfigStore.self) private var store
    @Environment(\.layoutDirection) private var systemDirection
    @AppStorage(PrefKey.rightToLeft) private var rightToLeft = false
    @AppStorage(PrefKey.displayMode) private var displayMode = DisplayMode.system
    @State private var settingsOpen = false

    var body: some View {
        // Rebuild every view when the direction changes. Switching it in place
        // leaves text and controls mirrored.
        HomeScreen()
            .environment(\.openStackyardSettings, { settingsOpen = true })
            .sheet(isPresented: $settingsOpen) { RootView() }
            .id(rightToLeft)
            .tint(Color.accessibleBlue)
            .preferredColorScheme(displayMode.colorScheme)
            .environment(\.layoutDirection, rightToLeft ? .rightToLeft : systemDirection)
            .onChange(of: store.config.settings.keepAwake, initial: true) { _, keepAwake in
                UIApplication.shared.isIdleTimerDisabled = keepAwake
            }
    }
}

enum AppTab: String {
    case general, display, dashboard, about
}

struct RootView: View {
    @SceneStorage("tab") private var tab = AppTab.general

    var body: some View {
        TabView(selection: $tab) {
            Tab("General", image: "sy-general", value: AppTab.general) {
                GeneralScreen()
            }
            Tab("Display", image: "sy-appearance", value: AppTab.display) {
                DisplayScreen()
            }
            Tab("Dashboard", image: "sy-dashboard", value: AppTab.dashboard) {
                DashboardScreen()
            }
            Tab("About", image: "sy-info", value: AppTab.about) {
                AboutScreen()
            }
        }
        .defaultTabBarPlacement(.sidebar)
    }
}
