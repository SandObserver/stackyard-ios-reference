import SwiftUI

struct AboutScreen: View {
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
                    Toggle("Right to Left", isOn: $rightToLeft)
                    .tint(Color.success)
                } header: {
                    Group {
                        Text("Reference")
                    }
                    .foregroundStyle(Color.accessibleSecondary)
                } footer: {
                    Text("Mirrors the app for checking layout.")
                        .foregroundStyle(Color.accessibleSecondary)
                }
            }
            .navigationTitle("About")
            .settingsCloseButton()
        }
    }
}
