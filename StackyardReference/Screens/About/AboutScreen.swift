import SwiftUI

struct AboutScreen: View {
    @AppStorage(PrefKey.stackyardAccent) private var stackyardAccent = false
    @AppStorage(PrefKey.rightToLeft) private var rightToLeft = false

    private struct LinkRow: Identifiable {
        let title: String
        let systemImage: String
        let url: URL
        var id: String { title }
    }

    private let links = [
        LinkRow(title: "Documentation", systemImage: "book", url: URL(string: "https://stackyard.sandobserver.com/docs/")!),
        LinkRow(title: "Report an Issue", systemImage: "ladybug", url: URL(string: "https://github.com/SandObserver/stackyard/issues")!),
        LinkRow(title: "Source Code", systemImage: "chevron.left.forwardslash.chevron.right", url: URL(string: "https://github.com/SandObserver/stackyard/tree/main")!),
        LinkRow(title: "Support", systemImage: "heart", url: URL(string: "https://stackyard.sandobserver.com/docs/support/")!),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ValueRow("Version", value: "1.28.0 (sample)")
                }

                Section {
                    ForEach(links) { link in
                        Link(destination: link.url) {
                            HStack {
                                Label(link.title, systemImage: link.systemImage)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "arrow.up.forward")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Color.accessibleSecondary)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                }

                Section {
                    Toggle("Stackyard Accent", isOn: $stackyardAccent)
                    Toggle("Right to Left", isOn: $rightToLeft)
                } header: {
                    Text("Reference")
                } footer: {
                    Text("Stackyard Accent swaps system blue for Stackyard's teal. Right to Left mirrors the app for checking layout.")
                }
            }
            .navigationTitle("About")
        }
    }
}
