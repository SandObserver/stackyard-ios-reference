import CoreSpotlight
import SwiftUI

@main
struct StackyardReferenceApp: App {
    @UIApplicationDelegateAdaptor(QuickActionAppDelegate.self) private var appDelegate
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
    private let rightToLeft = UserDefaults.standard.forcesRightToLeft
    @AppStorage(PrefKey.displayMode) private var displayMode = DisplayMode.system
    @State private var settingsOpen = false
    @SceneStorage("tab") private var settingsTab = AppTab.general
    @Environment(\.scenePhase) private var scenePhase
    @Namespace private var settingsZoom
    private let inbox = QuickActionInbox.shared

    private var language: String { store.home.settings.language }

    private var direction: LayoutDirection {
        rightToLeft || language == "fa" ? .rightToLeft : .leftToRight
    }

    /// Applies the language before any screen is built, and rebuilds them when
    /// it changes. Text made in code stays in the old language otherwise.
    private var languageKey: String {
        let key = "\(language)-\(direction)"
        if key != Self.appliedLanguage {
            Self.appliedLanguage = key
            AppLanguage.apply(language)
            UIView.appearance().semanticContentAttribute = direction == .rightToLeft ? .forceRightToLeft : .unspecified
        }
        // Set the windows on every pass. A window made after the first pass keeps the wrong direction otherwise.
        applyDirection(direction)
        applySpeechLanguage(language)
        return key
    }

    private static var appliedLanguage: String?

    var body: some View {
        // Rebuild every view when the direction changes. Switching it in place
        // leaves text and controls mirrored.
        Group {
            if store.source == nil {
                ConnectScreen()
                    .scrollDismissesKeyboard(.interactively)
                    .tint(Color.accent)
                    .toggleStyle(.greenSwitch)
            } else {
                HomeScreen()
                    .overlay { ServerProblem() }
            }
        }
            .id(languageKey)
            .environment(\.openStackyardSettings, EnvironmentAction { settingsOpen = true })
            .environment(\.openStackyardSettingsAt, EnvironmentAction { tab in
                settingsTab = tab
                settingsOpen = true
            })
            .environment(\.homeActive, !settingsOpen)
            .environment(\.settingsZoom, settingsZoom)
            .fullScreenCover(isPresented: $settingsOpen) {
                RootView(tab: $settingsTab)
                    .environment(\.layoutDirection, direction)
                    .id(languageKey)
                    .environment(\.closeStackyardSettings, EnvironmentAction { settingsOpen = false })
                    .navigationTransition(.zoom(sourceID: SettingsZoom.id, in: settingsZoom))
            }
            .environment(\.serverClient, store.client)
            .environment(\.iconLoader, store.iconLoader)
            .environment(\.locale, Locale(identifier: language))
            .onChange(of: displayMode, initial: true) { _, mode in
                applyAppearance(mode)
            }
            .environment(\.layoutDirection, direction)
            .task(id: LiveKey(active: scenePhase == .active, client: store.client.map(ObjectIdentifier.init))) {
                guard scenePhase == .active, store.client != nil else { return }
                await store.pollLive()
            }
            .background { ConfigEffects() }
            .task(id: SpotlightKey(entries: store.isServer ? SpotlightIndex.entries(store.home.items) : [], loader: store.iconLoader.map(ObjectIdentifier.init))) {
                guard store.isServer else {
                    SpotlightIndex.clear()
                    TileEntity.clear()
                    return
                }
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                let entries = SpotlightIndex.entries(store.home.items)
                TileEntity.save(entries)
                await SpotlightIndex.update(entries, icons: store.iconLoader)
            }
            .onContinueUserActivity(CSSearchableItemActionType) { activity in
                guard let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
                      let href = store.config.items.first(where: { $0.id == id })?.href,
                      let url = URL(string: href) else { return }
                UIApplication.shared.open(url)
            }
            .onAppear { ShakeToUndo.undoManager = store.undoManager }
            .saveNoticeAlert()
            .onChange(of: store.source) { _, source in
                if source == nil { settingsOpen = false }
            }
            .onChange(of: QuickActionKey(connected: store.source != nil, language: languageKey), initial: true) { _, key in
                QuickAction.publish(connected: key.connected)
            }
            .onChange(of: inbox.pending, initial: true) { _, action in
                guard let action else { return }
                inbox.pending = nil
                guard store.source != nil else { return }
                if action == .settings {
                    settingsOpen = true
                } else if settingsOpen {
                    settingsOpen = false
                    Task {
                        try? await Task.sleep(for: .milliseconds(600))
                        inbox.forHome = action
                    }
                } else {
                    inbox.forHome = action
                }
            }
    }
}

private struct QuickActionKey: Equatable {
    let connected: Bool
    let language: String
}

/// Sheets and covers take their direction from the window, not from the view
/// that presents them.
private func applyDirection(_ direction: LayoutDirection) {
    for scene in UIApplication.shared.connectedScenes {
        for window in (scene as? UIWindowScene)?.windows ?? [] {
            if direction == .rightToLeft {
                window.traitOverrides.layoutDirection = .rightToLeft
            } else {
                window.traitOverrides.remove(UITraitLayoutDirection.self)
            }
        }
    }
}

/// VoiceOver speaks in the iPhone's language unless told otherwise.
private func applySpeechLanguage(_ code: String) {
    func base(_ identifier: String) -> String {
        let full = Locale.Language(identifier: Locale.Language(identifier: identifier).maximalIdentifier)
        return [full.languageCode?.identifier, full.script?.identifier].compactMap { $0 }.joined(separator: "-")
    }
    let system = Locale.preferredLanguages.first ?? "en"
    let speech: String? = base(system) == base(code) ? nil : code
    UIApplication.shared.accessibilityLanguage = speech
    for scene in UIApplication.shared.connectedScenes {
        for window in (scene as? UIWindowScene)?.windows ?? [] {
            window.accessibilityLanguage = speech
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
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        TabView(selection: $tab) {
            Tab("General", image: "sy-general", value: AppTab.general) {
                GeneralScreen().environment(\.layoutDirection, direction)
            }
            Tab("Display", image: "sy-appearance", value: AppTab.display) {
                DisplayScreen().environment(\.layoutDirection, direction)
            }
            Tab("Dashboard", image: "sy-dashboard", value: AppTab.dashboard) {
                DashboardScreen().environment(\.layoutDirection, direction)
            }
            Tab("About", image: "sy-info", value: AppTab.about) {
                AboutScreen().environment(\.layoutDirection, direction)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .tabViewStyle(.sidebarAdaptable)
        .sidebarOnWideScreens()
        .tint(Color.accent)
        .toggleStyle(.greenSwitch)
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
                    .keyboardShortcut(.cancelAction)
                    .tint(Color(uiColor: .label))
            }
        }
    }
}

private struct SpotlightKey: Equatable {
    let entries: [SpotlightIndex.Entry]
    let loader: ObjectIdentifier?
}

/// Shown over an empty home screen when the server can't be loaded.
private struct ServerProblem: View {
    @Environment(ConfigStore.self) private var store

    var body: some View {
        if store.isServer, store.config.items.isEmpty {
            if let error = store.lastError {
                let offline = !NetworkState.shared.online
                ContentUnavailableView {
                    Label {
                        if offline {
                            Text("You're Offline")
                        } else if case .unreachable = error {
                            Text("Stackyard Is Out of Reach")
                        } else {
                            Text("Can't Load Dashboard")
                        }
                    } icon: {
                        MotionGlyph("sy-warning")
                    }
                } description: {
                    if offline {
                        Text("This iPhone isn't connected to the internet or a local network. Stackyard loads again when it reconnects.")
                    } else {
                        Text(error.message)
                    }
                } actions: {
                    Button("Try Again") { Task { await store.refresh() } }
                        .buttonStyle(.glassProminent)
                    Button("Sign Out") { Task { await store.disconnect() } }
                }
                .background(.regularMaterial)
                .onChange(of: NetworkState.shared.online) { _, online in
                    if online { Task { await store.refresh() } }
                }
            } else {
                VStack(spacing: 12) {
                    LoadingLogo().font(.system(size: 44))
                    Text("Loading Dashboard").font(.subheadline).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.updatesFrequently)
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

/// Watches the whole config. It is a separate view, so its updates do not
/// rebuild the app.
private struct ConfigEffects: View {
    @Environment(ConfigStore.self) private var store

    var body: some View {
        Color.clear
            .onChange(of: store.config.settings.keepAwake, initial: true) { _, keepAwake in
                UIApplication.shared.isIdleTimerDisabled = keepAwake
            }
            .onChange(of: store.config) { store.scheduleSave() }
            .accessibilityHidden(true)
    }
}
