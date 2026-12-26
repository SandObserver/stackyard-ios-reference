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

    private let links = [
        LinkRow(title: "Documentation", icon: "docs", url: URL(string: "https://stackyard.sandobserver.com/docs/")!),
        LinkRow(title: "Report an Issue", icon: "bug", url: URL(string: "https://github.com/SandObserver/stackyard/issues")!),
        LinkRow(title: "Source Code", icon: "github", url: URL(string: "https://github.com/SandObserver/stackyard/tree/main")!),
        LinkRow(title: "Support", icon: "heart", url: URL(string: "https://stackyard.sandobserver.com/docs/support/")!),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    switch store.source {
                    case .server(let url):
                        ValueRow("Server", value: url.absoluteString)
                        if let version = store.serverVersion {
                            ValueRow("Version", value: version)
                        }
                        Button("Sign Out", role: .destructive) { confirmSignOut = true }
                    default:
                        ValueRow("Dashboard", value: "Demo")
                        Button("Connect to a Server") { Task { await store.disconnect() } }
                    }
                } footer: {
                    if store.isServer {
                        Text(store.saving ? "Saving…" : "Changes save to this server.")
                            .foregroundStyle(Color.accessibleSecondary)
                    }
                }
                .confirmationDialog("Sign out of this server?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                    Button("Sign Out", role: .destructive) { Task { await store.disconnect() } }
                }

                Section {
                    ForEach(links) { link in
                        Link(destination: link.url) {
                            HStack {
                                Label { Text(link.title) } icon: { StackyardIcon(link.icon) }
                                    .foregroundStyle(.primary)
                                Spacer()
                                StackyardIcon("external")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Color.accessibleSecondary)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                }

                Section {
                    Toggle("Right to Left", isOn: $rightToLeft)
                        .tint(Color.success)
                    Toggle("Demo Widget Data", isOn: $demoWidgetData)
                        .tint(Color.success)
                } header: {
                    Group {
                        Text("Reference")
                    }
                    .foregroundStyle(Color.accessibleSecondary)
                } footer: {
                    Text("Right to Left mirrors the app for checking layout. Demo Widget Data shows Stackyard's demo data in Books, Downloads and Disk Health when their data does not load.")
                        .foregroundStyle(Color.accessibleSecondary)
                }
            }
            .navigationTitle("About")
            .settingsCloseButton()
        }
    }
}
