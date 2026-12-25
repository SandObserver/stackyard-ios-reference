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
    @AppStorage(PrefKey.stackyardAccent) private var stackyardAccent = false
    @AppStorage(PrefKey.rightToLeft) private var rightToLeft = false
    @AppStorage(PrefKey.displayMode) private var displayMode = DisplayMode.system

    var body: some View {
        RootView()
            .tint(stackyardAccent ? Color.stackyardAccent : Color.accessibleBlue)
            .foregroundStyle(Color.primary, Color.accessibleSecondary)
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
            Tab("General", systemImage: "gearshape", value: AppTab.general) {
                GeneralScreen()
            }
            Tab("Display", systemImage: "sun.max", value: AppTab.display) {
                DisplayScreen()
            }
            Tab("Dashboard", systemImage: "square.grid.2x2", value: AppTab.dashboard) {
                DashboardScreen()
            }
            Tab("About", systemImage: "info.circle", value: AppTab.about) {
                AboutScreen()
            }
        }
    }
}
