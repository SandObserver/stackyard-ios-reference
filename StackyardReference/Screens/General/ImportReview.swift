import SwiftUI

/// What an import from another dashboard or from Docker labels would add and
/// skip. Import appends; nothing already on the dashboard changes.
struct ImportReview: View {
    let output: ForeignImport.Output
    let nothingText: String
    @Environment(ConfigStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var allowSelfSigned = false
    @State private var problem: String?

    private var apps: [JSONValue] { output.items.filter { $0.objectValue?["type"]?.stringValue == "app" } }
    private var folders: [JSONValue] { output.items.filter { $0.objectValue?["type"]?.stringValue == "folder" } }
    private var insecure: [JSONValue] { ForeignImport.insecureApps(output.items) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                } footer: {
                    Text(apps.isEmpty ? nothingText : String(localized: "Nothing already on your dashboard changes.")).foregroundStyle(Color.accessibleSecondary)
                }
                if !apps.isEmpty {
                    Section("Apps to Add (\(apps.count))") {
                        ForEach(Array(apps.enumerated()), id: \.offset) { _, app in
                            let o = app.objectValue ?? [:]
                            let ping = o["monitoring"]?.objectValue?["healthcheck"]?.objectValue?["pingUrl"]?.stringValue
                            entry(o["label"]?.stringValue ?? "", detail: [o["href"]?.stringValue, ping.map { String(localized: "polls \($0)") }].compactMap { $0 }.joined(separator: "\n"))
                        }
                    }
                }
                if !folders.isEmpty {
                    Section("Folders to Create (\(folders.count))") {
                        ForEach(Array(folders.enumerated()), id: \.offset) { _, folder in
                            let o = folder.objectValue ?? [:]
                            let count = o["children"]?.arrayValue?.count ?? 0
                            entry(o["label"]?.stringValue ?? "", detail: String(localized: "\(count) apps"))
                        }
                    }
                }
                if !apps.isEmpty, !output.notes.isEmpty {
                    Section("Imported with Changes (\(output.notes.count))") {
                        ForEach(Array(output.notes.enumerated()), id: \.offset) { _, note in
                            entry(Self.place(note.group, note.name), detail: Self.noteText(note.code, note.detail ?? ""))
                        }
                    }
                }
                if !output.skipped.isEmpty {
                    Section("Not Imported (\(output.skipped.count))") {
                        ForEach(Array(output.skipped.enumerated()), id: \.offset) { _, skip in
                            entry(Self.place(skip.group, skip.name), detail: Self.skipText(skip.reason, skip.detail ?? ""))
                        }
                    }
                }
                if !apps.isEmpty, !insecure.isEmpty {
                    Section {
                        Toggle("Allow Self-Signed Certificate", isOn: $allowSelfSigned)
                        ForEach(Array(insecure.enumerated()), id: \.offset) { _, app in
                            Text(verbatim: app.objectValue?["label"]?.stringValue ?? "")
                        }
                    } header: {
                        Text("Self-Signed Certificates (\(insecure.count))")
                    } footer: {
                        Text("Turn on only for a service on your own network that uses its own certificate.").foregroundStyle(Color.accessibleSecondary)
                    }
                }
                if let problem {
                    Section {
                    } footer: {
                        Label(problem, image: "sy-warning").foregroundStyle(Color.accessibleRed)
                    }
                }
            }
            .navigationTitle("Import")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if apps.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", role: .close) { dismiss() }
                    }
                } else {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", role: .cancel) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Import", role: .confirm) { importItems() }
                            .foregroundStyle(Color.onAccent)
                    }
                }
            }
        }
    }

    private func entry(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title.isEmpty ? String(localized: "this file") : title)
            if !detail.isEmpty {
                Text(verbatim: detail)
                    .font(.subheadline)
                    .foregroundStyle(Color.accessibleSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Appends, never merges. An id already on the dashboard stops the import.
    private func importItems() {
        let list = allowSelfSigned ? output.items : ForeignImport.clearSkipTls(output.items)
        let taken = Set(store.config.items.map(\.id))
        var items: [Item] = []
        for value in list {
            guard let raw = value.objectValue else { continue }
            let item = Item(raw: raw)
            if taken.contains(item.id) {
                let text = String(localized: "\(item.label) is already on the dashboard. Import again.")
                problem = text
                announce(text)
                return
            }
            items.append(item)
        }
        store.config.items.append(contentsOf: items)
        dismiss()
    }

    private static func place(_ group: String?, _ name: String?) -> String {
        [group, name].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " / ")
    }

    static func skipText(_ reason: String, _ detail: String) -> String {
        switch reason {
        case "no-label": String(localized: "no name")
        case "no-href": String(localized: "no link")
        case "unsafe-href": String(localized: "unsupported link scheme")
        case "placeholder-href": String(localized: "the link needs a variable only the other dashboard can fill in")
        case "relative-href": String(localized: "the link has no address, only a path")
        case "unreadable": String(localized: "this entry is not in a shape the file format allows")
        case "unparsable": String(localized: "line \(detail) could not be read")
        case "no-name-or-group": String(localized: "the container has no homepage.name or homepage.group label")
        case "file-yaml": String(localized: "the importer cannot read the YAML on line \(detail)")
        case "file-too-large": String(localized: "too many entries to import")
        case "file-unknown": String(localized: "not a gethomepage or Dashy config")
        default: reason
        }
    }

    static func noteText(_ code: String, _ detail: String) -> String {
        switch code {
        case "icon-dropped": String(localized: "icon dropped: \(detail)")
        case "ping-dropped": String(localized: "ICMP ping dropped: \(detail)")
        case "scheme-added": String(localized: "http:// added to the link: \(detail)")
        case "health-url-dropped": String(localized: "health check address dropped, it is not a full web address: \(detail)")
        case "name-shortened": String(localized: "name too long, shortened")
        case "login-removed": String(localized: "username and password removed from the address: \(detail)")
        case "container-on-remote": String(localized: "container ignored, it runs on \(detail)")
        case "group-flattened": String(localized: "nested group became its own folder")
        case "subitems-flattened": String(localized: "sub-item moved into the folder")
        case "widget-as-link": String(localized: "widget imported as a link")
        case "widgets-dropped": String(localized: "\(detail) section widgets dropped")
        case "fields-dropped": String(localized: "fields dropped: \(detail)")
        case "pages-not-followed": String(localized: "\(detail) extra pages not followed")
        case "local-url-dropped": String(localized: "second local address dropped: \(detail)")
        default: code
        }
    }
}
