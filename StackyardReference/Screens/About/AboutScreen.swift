import SwiftUI

struct AboutScreen: View {
    @AppStorage(PrefKey.stackyardAccent) private var stackyardAccent = false
    @AppStorage(PrefKey.rightToLeft) private var rightToLeft = false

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
                    ValueRow("Version", value: "1.28.0 (sample)")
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
                    Toggle("Stackyard Accent", isOn: $stackyardAccent)
                    Toggle("Right to Left", isOn: $rightToLeft)
                } header: {
                    Group {
                        Text("Reference")
                    }
                    .foregroundStyle(Color.accessibleSecondary)
                } footer: {
                    Text("Stackyard Accent swaps the accessible blue for Stackyard's teal. Right to Left mirrors the app for checking layout.")
                        .foregroundStyle(Color.accessibleSecondary)
                }
            }
            .navigationTitle("About")
        }
    }
}
