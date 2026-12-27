import SwiftUI

@main
struct StackyardReferenceApp: App {
    @State private var store = ConfigStore.restored()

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
    @SceneStorage("tab") private var settingsTab = AppTab.general
    @Environment(\.scenePhase) private var scenePhase
    @Namespace private var settingsZoom

    var body: some View {
        // Rebuild every view when the direction changes. Switching it in place
        // leaves text and controls mirrored.
        Group {
            if store.source == nil {
                ConnectScreen()
            } else {
                HomeScreen()
                    .overlay { ServerProblem() }
            }
        }
            .environment(\.openStackyardSettings, { settingsOpen = true })
            .environment(\.openStackyardSettingsAt, { tab in
                settingsTab = tab
                settingsOpen = true
            })
            .environment(\.settingsZoom, settingsZoom)
            .fullScreenCover(isPresented: $settingsOpen) {
                RootView(tab: $settingsTab)
                    .environment(\.closeStackyardSettings, { settingsOpen = false })
                    .navigationTransition(.zoom(sourceID: SettingsZoom.id, in: settingsZoom))
            }
            .environment(\.serverClient, store.client)
            .environment(\.iconLoader, store.iconLoader)
            .id(rightToLeft)
            .onChange(of: displayMode, initial: true) { _, mode in
                applyAppearance(mode)
            }
            .environment(\.layoutDirection, rightToLeft ? .rightToLeft : systemDirection)
            .onChange(of: store.config.settings.keepAwake, initial: true) { _, keepAwake in
                UIApplication.shared.isIdleTimerDisabled = keepAwake
            }
            .task(id: LiveKey(active: scenePhase == .active, client: store.client.map(ObjectIdentifier.init))) {
                guard scenePhase == .active, store.client != nil else { return }
                await store.pollLive()
            }
            .onChange(of: store.config) { store.scheduleSave() }
            .saveNoticeAlert()
            .onChange(of: store.source) { _, source in
                if source == nil { settingsOpen = false }
            }
    }
}

/// Sets every window's style, so open sheets and covers change at once.
private func applyAppearance(_ mode: DisplayMode) {
    let style: UIUserInterfaceStyle = switch mode.colorScheme {
    case .dark: .dark
    case .light: .light
    default: .unspecified
    }
    for scene in UIApplication.shared.connectedScenes {
        for window in (scene as? UIWindowScene)?.windows ?? [] {
            window.overrideUserInterfaceStyle = style
        }
    }
}

private struct LiveKey: Equatable {
    let active: Bool
    let client: ObjectIdentifier?
}

enum AppTab: String {
    case general, display, dashboard, about
}

struct RootView: View {
    @Binding var tab: AppTab
    @Environment(\.closeStackyardSettings) private var close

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
        .sidebarOnWideScreens()
        .saveNoticeAlert()
        .accessibilityAction(.escape) { close() }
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

/// Shown over an empty home screen when the server can't be loaded.
private struct ServerProblem: View {
    @Environment(ConfigStore.self) private var store

    var body: some View {
        if store.isServer, store.config.items.isEmpty {
            if let error = store.lastError {
                ContentUnavailableView {
                    Label("Can't Load Dashboard", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error.message)
                } actions: {
                    Button("Try Again") { Task { await store.refresh() } }
                        .buttonStyle(.glassProminent)
                    Button("Sign Out") { Task { await store.disconnect() } }
                }
                .background(.regularMaterial)
            } else {
                ProgressView("Loading Dashboard")
                    .padding(24)
                    .background(.regularMaterial, in: .rect(cornerRadius: 20))
            }
        }
    }
}

extension View {
    /// Shows what went wrong with the last save to the server.
    func saveNoticeAlert() -> some View {
        modifier(SaveNoticeAlert())
    }
}

private struct SaveNoticeAlert: ViewModifier {
    @Environment(ConfigStore.self) private var store

    func body(content: Content) -> some View {
        @Bindable var store = store
        content.alert(store.notice?.title ?? "", isPresented: Binding { store.notice != nil } set: { if !$0 { store.notice = nil } }, presenting: store.notice) { _ in
            Button("OK") {}
        } message: { notice in
            Text(notice.message)
        }
    }
}
