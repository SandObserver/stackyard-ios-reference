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
    @Namespace private var settingsZoom

    var body: some View {
        // Rebuild every view when the direction changes. Switching it in place
        // leaves text and controls mirrored.
        HomeScreen()
            .environment(\.openStackyardSettings, { settingsOpen = true })
            .environment(\.settingsZoom, settingsZoom)
            .fullScreenCover(isPresented: $settingsOpen) {
                RootView()
                    .environment(\.closeStackyardSettings, { settingsOpen = false })
                    .navigationTransition(.zoom(sourceID: SettingsZoom.id, in: settingsZoom))
            }
            .id(rightToLeft)
            .tint(Color.accent)
            .toggleStyle(SuccessSwitch())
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
    @Environment(\.closeStackyardSettings) private var close

    var body: some View {
        TabView(selection: $tab) {
            Tab("General", image: "sy-general", value: AppTab.general) {
                GeneralScreen().tint(Color.accent)
            }
            Tab("Display", image: "sy-appearance", value: AppTab.display) {
                DisplayScreen().tint(Color.accent)
            }
            Tab("Dashboard", image: "sy-dashboard", value: AppTab.dashboard) {
                DashboardScreen().tint(Color.accent)
            }
            Tab("About", image: "sy-info", value: AppTab.about) {
                AboutScreen().tint(Color.accent)
            }
        }
        .tint(Color.accentStrong)
        .sidebarOnWideScreens()
        .accessibilityAction(.escape) { close() }
    }
}

/// The iOS switch in the web's success green.
struct SuccessSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration)
            .toggleStyle(.switch)
            .tint(Color.success)
    }
}

private extension View {
    /// Shows the tabs as a sidebar on the iPhone Duo's inner display. The
    /// setting needs the iOS 27 SDK.
    @ViewBuilder
    func sidebarOnWideScreens() -> some View {
        #if compiler(>=6.4)
        if #available(iOS 27, *) {
            defaultTabBarPlacement(.sidebar)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

extension View {
    /// The button that closes Settings and returns to the home screen.
    func settingsCloseButton() -> some View {
        modifier(SettingsCloseButton())
    }
}

private struct SettingsCloseButton: ViewModifier {
    @Environment(\.closeStackyardSettings) private var close

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .close) { close() }
            }
        }
    }
}
