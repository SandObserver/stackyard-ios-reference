import SwiftUI
import UniformTypeIdentifiers

/// Finds an icon in the server's catalogues as a grid. Pushed from the editor. Upload and the first
/// letter are in the toolbar menu. A typed name or URL can be used as is.
struct IconPicker: View {
    @Binding var iconUrl: String?
    let label: String
    @Environment(ConfigStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var hits: [ServerClient.IconHit] = []
    @State private var searching = false
    @State private var failure: String?
    @State private var importing = false
    @State private var uploading = false
    @State private var uploadError: String?
    @ScaledMetric(relativeTo: .body) private var cell: CGFloat = 84

    private var typed: String { query.trimmingCharacters(in: .whitespaces) }
    private var looksLikeAddress: Bool { typed.contains("/") || typed.contains(".") }

    var body: some View {
        ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: cell), spacing: 12)], spacing: 16) {
                    ForEach(hits) { hit in
                        tile(hit)
                    }
                }
                .padding()
            }
            .overlay { emptyState }
            .navigationTitle("Choose Icon")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name or full URL")
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .onSubmit(of: .search) {
                if hits.isEmpty, !typed.isEmpty { choose(typed) }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            importing = true
                        } label: {
                            Label("Upload Icon…", image: "sy-photo")
                        }
                        .disabled(!store.isServer)
                        if !typed.isEmpty {
                            Button {
                                choose(typed)
                            } label: {
                                Label("Use “\(typed)”", image: "sy-link")
                            }
                        }
                        Button {
                            choose(nil)
                        } label: {
                            Label("Use First Letter", image: "sy-letter")
                        }
                    } label: {
                        if uploading {
                            ProgressView().accessibilityLabel("Uploading")
                        } else {
                            Label("More", image: "sy-more")
                        }
                    }
                }
            }
            .onAppear { if query.isEmpty { query = label } }
            .task(id: query) { await search() }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.png, .ico, .svg]) { result in
                guard case .success(let url) = result else { return }
                upload(url)
            }
            .alert("Icon Not Uploaded", isPresented: Binding { uploadError != nil } set: { if !$0 { uploadError = nil } }) {
                Button("OK") {}
            } message: {
                Text(uploadError ?? "")
            }
    }

    private func tile(_ hit: ServerClient.IconHit) -> some View {
        let selected = iconUrl == hit.ref || hit.variants.contains { $0.ref == iconUrl }
        return Button {
            choose(hit.ref)
        } label: {
            VStack(spacing: 6) {
                ItemIcon(item: preview(hit.ref), fixedSide: 56)
                    .overlay(alignment: .bottomTrailing) {
                        if selected {
                            StackyardIcon("success", size: 22)
                                .foregroundStyle(.tint)
                                .background { Circle().fill(Color(.systemBackground)) }
                                .offset(x: 6, y: 6)
                        }
                    }
                Text(hit.name)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(hit.name), from \(hit.source)"))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private var emptyState: some View {
        if !hits.isEmpty {
            EmptyView()
        } else if !store.isServer {
            ContentUnavailableView {
                Label("Icon Search Needs a Server", image: "sy-search")
            } description: {
                Text("Connect to Stackyard to search its icon catalogues. You can still use a name or URL.")
            } actions: {
                if !typed.isEmpty { Button("Use “\(typed)”") { choose(typed) } }
            }
        } else if let failure {
            ContentUnavailableView { Label { Text("No Results") } icon: { MotionGlyph("sy-warning") } } description: { Text(failure) }
        } else if searching {
            ProgressView(String(localized: "Searching…"))
        } else if !typed.isEmpty {
            ContentUnavailableView {
                Label {
                    Text(looksLikeAddress ? String(localized: "Use This Address?") : String(localized: "No Icon Found"))
                } icon: {
                    if looksLikeAddress { Image("sy-link") } else { MotionGlyph("sy-search") }
                }
            } description: {
                Text(looksLikeAddress
                     ? String(localized: "Stackyard loads the icon from this address.")
                     : String(localized: "Upload your own, or leave it empty to use the first letter."))
            } actions: {
                if looksLikeAddress { Button("Use Address") { choose(typed) } }
            }
        }
    }

    private func preview(_ ref: String) -> Item {
        var item = Item.new(.app)
        item.label = label
        item.iconUrl = ref
        return item
    }

    private func choose(_ value: String?) {
        iconUrl = value
        dismiss()
    }

    private func search() async {
        failure = nil
        guard let client = store.client, !typed.isEmpty, !looksLikeAddress else {
            hits = []
            return
        }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        searching = true
        defer { searching = false }
        do throws(ServerError) {
            let found = try await client.searchIcons(typed)
            guard !Task.isCancelled else { return }
            hits = found
        } catch {
            guard !Task.isCancelled else { return }
            hits = []
            failure = String(localized: "Icon catalogues could not be reached.")
        }
    }

    private func upload(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let client = store.client else { return }
        guard let data = try? Data(contentsOf: url) else {
            uploadError = String(localized: "The file couldn't be read.")
            return
        }
        guard data.count <= 2 * 1024 * 1024 else {
            uploadError = String(localized: "An icon can be at most 2 MB.")
            return
        }
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        uploading = true
        Task {
            defer { uploading = false }
            do throws(ServerError) {
                choose(try await client.uploadIcon(data, filename: url.lastPathComponent, mimeType: mime))
            } catch {
                uploadError = error.message
            }
        }
    }
}
