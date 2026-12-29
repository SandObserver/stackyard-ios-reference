import SwiftUI

struct AboutScreen: View {
    @AppStorage(PrefKey.demoWidgetData) private var demoWidgetData = false
    @Environment(ConfigStore.self) private var store
    @State private var confirmSignOut = false

    private struct LinkRow: Identifiable {
        let title: String
        let icon: String
        let url: URL
        var id: String { title }
    }

    @State private var versionInfo: ServerClient.VersionInfo?

    private let links = [
        LinkRow(title: String(localized: "Documentation"), icon: "docs", url: URL(string: "https://stackyard.sandobserver.com/docs/")!),
        LinkRow(title: String(localized: "Report an Issue"), icon: "bug", url: URL(string: "https://github.com/SandObserver/stackyard/issues")!),
        LinkRow(title: String(localized: "Source Code"), icon: "github", url: URL(string: "https://github.com/SandObserver/stackyard/tree/main")!),
        LinkRow(title: String(localized: "Support"), icon: "heart", url: URL(string: "https://stackyard.sandobserver.com/docs/support/")!),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    switch store.source {
                    case .server(let url):
                        ServerRow(url: url)
                        if let version = versionInfo?.current ?? store.serverVersion {
                            VersionRow(version: version.replacing(/^v/, with: ""))
                        }
                        if versionInfo?.updateAvailable == true, let latest = versionInfo?.latest {
                            Link(destination: URL(string: "https://github.com/SandObserver/stackyard/releases/latest")!) {
                                HStack {
                                    Label(String(localized: "Update to v\(latest.replacing(/^v/, with: ""))"), image: "sy-up")
                                    Spacer()
                                    StackyardIcon("external", size: 14)
                                        .foregroundStyle(Color.accessibleSecondary)
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                        Button("Sign Out", role: .destructive) { confirmSignOut = true }
                    default:
                        ValueRow(String(localized: "Dashboard"), value: String(localized: "Demo"))
                        Button("Connect to a Server") { Task { await store.disconnect() } }
                    }
                } footer: {
                    if store.isServer {
                        Text(store.saving ? String(localized: "Saving…") : String(localized: "Changes save to this server.")).foregroundStyle(Color.accessibleSecondary)
                    }
                }
                .confirmationDialog("Sign out of this server?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                    Button("Sign Out", role: .destructive) { Task { await store.disconnect() } }
                }

                Section {
                    ForEach(links) { link in
                        Link(destination: link.url) {
                            HStack {
                                Label {
                                    Text(link.title).foregroundStyle(Color(uiColor: .label))
                                } icon: {
                                    Image("sy-\(link.icon)").foregroundStyle(Color.accent)
                                }
                                Spacer()
                                StackyardIcon("external", size: 14)
                                    .foregroundStyle(Color.accessibleSecondary)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                }

                Section {
                    Toggle("Demo Widget Data", isOn: $demoWidgetData)
                } header: {
                    Text("Reference")
                } footer: {
                    Text("Demo Widget Data shows sample data in Backup, Books, Connections, Disk Health, Downloads and GitHub when their data does not load.").foregroundStyle(Color.accessibleSecondary)
                }

                Section {
                    AboutSignature()
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 28, leading: 0, bottom: 12, trailing: 0))
                }
            }
            .navigationTitle("About")
            .task(id: store.client.map(ObjectIdentifier.init)) {
                versionInfo = await store.client?.versionInfo()
            }
            .settingsCloseButton()
        }
    }
}

/// The logo and wordmark at the end of About. A tap on the logo pops its
/// spokes one after another, then turns the arc once.
private struct AboutSignature: View {
    @State private var hop = 0
    @State private var spin = 0
    @State private var tick = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 12) {
            ZStack(alignment: Alignment(horizontal: .center, vertical: .firstTextBaseline)) {
                Image("sy-logo-arc")
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(Color.accent)
                    .symbolEffect(.rotate.clockwise, options: .nonRepeating, value: spin)
                Image("sy-logo-ink")
                    .foregroundStyle(.primary)
                    .symbolEffect(.bounce.byLayer, options: .nonRepeating, value: hop)
            }
            .font(.system(size: 56))
            .contentShape(Circle())
            .onTapGesture { play() }
            .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.6), trigger: tick)
            Image("Wordmark")
                .resizable()
                .scaledToFit()
                .frame(height: 18)
                .foregroundStyle(.primary)
            Text(verbatim: "© SandObserver")
                .font(.caption)
                .foregroundStyle(Color.accessibleSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Stackyard, © SandObserver"))
    }

    private func play() {
        guard !reduceMotion else { return }
        hop += 1
        Task {
            for _ in 0..<3 {
                tick += 1
                try? await Task.sleep(for: .milliseconds(90))
            }
            try? await Task.sleep(for: .milliseconds(80))
            spin += 1
        }
    }
}

private struct ServerRow: View {
    let url: URL
    @Environment(ConfigStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let alive = store.lastError == nil
        LabeledContent {
            HStack(spacing: 6) {
                Image("sy-status-dot")
                    .font(.system(size: 9))
                    .foregroundStyle(alive ? Color.accent : Color.accessibleSecondary)
                    .symbolEffect(.bounce, options: .nonRepeating, value: reduceMotion ? 0 : store.heartbeat)
                    .accessibilityHidden(true)
                Text(url.absoluteString).foregroundStyle(Color.accessibleSecondary)
            }
        } label: {
            Text("Server")
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(alive ? Text("Reachable") : Text("Not Reachable"))
    }
}

private struct VersionRow: View {
    let version: String
    @State private var showsRelease = false
    @State private var released: Date?

    var body: some View {
        Button {
            withAnimation(.snappy) { showsRelease.toggle() }
            if released == nil { Task { released = await Self.releaseDate(of: version) } }
        } label: {
            LabeledContent {
                Text(shown)
                    .foregroundStyle(Color.accessibleSecondary)
                    .contentTransition(.numericText())
            } label: {
                Text("Version").foregroundStyle(Color(uiColor: .label))
            }
        }
        .accessibilityHint(Text("Shows when this version was released."))
    }

    private var shown: String {
        guard showsRelease, let released else { return version }
        return String(localized: "Released \(released.formatted(.relative(presentation: .named)))")
    }

    private struct Release: Decodable { let published_at: Date }

    private static func releaseDate(of version: String) async -> Date? {
        guard let url = URL(string: "https://api.github.com/repos/SandObserver/stackyard/releases/tags/v\(version)"),
              let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(Release.self, from: data))?.published_at
    }
}
