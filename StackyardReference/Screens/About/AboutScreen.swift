import SwiftUI

struct AboutScreen: View {
    @AppStorage(PrefKey.rightToLeft) private var rightToLeft = false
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
        LinkRow(title: "Documentation", icon: "book", url: URL(string: "https://stackyard.sandobserver.com/docs/")!),
        LinkRow(title: "Report an Issue", icon: "ladybug", url: URL(string: "https://github.com/SandObserver/stackyard/issues")!),
        LinkRow(title: "Source Code", icon: "chevron.left.forwardslash.chevron.right", url: URL(string: "https://github.com/SandObserver/stackyard/tree/main")!),
        LinkRow(title: "Support", icon: "heart", url: URL(string: "https://stackyard.sandobserver.com/docs/support/")!),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    switch store.source {
                    case .server(let url):
                        ValueRow("Server", value: url.absoluteString)
                        if let version = versionInfo?.current ?? store.serverVersion {
                            ValueRow("Version", value: version.replacing(/^v/, with: ""))
                        }
                        if versionInfo?.updateAvailable == true, let latest = versionInfo?.latest {
                            Link(destination: URL(string: "https://github.com/SandObserver/stackyard/releases/latest")!) {
                                HStack {
                                    Label("Update to v\(latest.replacing(/^v/, with: ""))", systemImage: "arrow.down.circle")
                                    Spacer()
                                    Image(systemName: "arrow.up.right")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                        Button("Sign Out", role: .destructive) { confirmSignOut = true }
                    default:
                        ValueRow("Dashboard", value: "Demo")
                        Button("Connect to a Server") { Task { await store.disconnect() } }
                    }
                } footer: {
                    if store.isServer {
                        Text(store.saving ? "Saving…" : "Changes save to this server.")
                    }
                }
                .confirmationDialog("Sign out of this server?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                    Button("Sign Out", role: .destructive) { Task { await store.disconnect() } }
                }

                Section {
                    ForEach(links) { link in
                        Link(destination: link.url) {
                            HStack {
                                Label { Text(link.title) } icon: { Image(systemName: link.icon) }
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                }

                Section {
                    Toggle("Right to Left", isOn: $rightToLeft)
                    Toggle("Demo Widget Data", isOn: $demoWidgetData)
                } header: {
                    Text("Reference")
                } footer: {
                    Text("Right to Left mirrors the app for checking layout. Demo Widget Data shows sample data in Books, Downloads and Disk Health when their data does not load.")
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
