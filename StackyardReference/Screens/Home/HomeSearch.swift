import SwiftUI

/// Search over the blurred home screen: the system search field and a list
/// of matching apps and folders.
struct HomeSearch: View {
    let open: (Item) -> Void
    let close: () -> Void
    @Environment(ConfigStore.self) private var store
    @State private var query = ""
    @State private var active = false
    @State private var expanded: Set<String> = []
    @State private var blankHeight: CGFloat = 0

    private static let topHitMax = 4
    private static let sectionRows = 4

    var body: some View {
        NavigationStack {
            List {
                ForEach(groups) { group in
                    section(group)
                }
            }
            .scrollContentBackground(.hidden)
            .containerBackground(.clear, for: .navigation)
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                max(0, geo.containerSize.height - (geo.contentSize.height - geo.contentOffset.y))
            } action: { _, height in
                blankHeight = height
            }
            .overlay(alignment: .bottom) {
                Color.clear
                    .contentShape(Rectangle())
                    .frame(height: blankHeight)
                    .onTapGesture { close() }
                    .accessibilityHidden(true)
            }
            .overlay {
                if !trimmed.isEmpty && matches.isEmpty {
                    ContentUnavailableView.search(text: trimmed)
                        .modifier(SearchWiggle())
                        .allowsHitTesting(false)
                }
            }
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { close() }
                        .keyboardShortcut(.cancelAction)
                        .tint(Color(uiColor: .label))
                }
            }
            .searchable(text: $query, isPresented: $active, prompt: "Apps and Folders")
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .onSubmit(of: .search) { if let first = matches.first { open(first) } }
        }
        .accessibilityAction(.escape) { close() }
        .task { active = true }
    }

    private var trimmed: String { query.lowercased().trimmingCharacters(in: .whitespaces) }

    private struct Group: Identifiable {
        let id: String
        let title: LocalizedStringKey
        let items: [Item]
        let limit: Int
    }

    /// Items whose name contains the query; those with a word that starts
    /// with it win when there are any. Same as the web.
    private var matches: [Item] {
        let q = trimmed
        guard !q.isEmpty else { return [] }
        let all = store.config.items.filter { $0.kind == .app || $0.kind == .folder }
        let found = all.filter { $0.label.lowercased().contains(q) }
        let starts = found.filter { Self.words($0.label).contains { $0.hasPrefix(q) } }
        return starts.isEmpty ? found : starts
    }

    private static func words(_ label: String) -> [String] {
        label.lowercased().split(whereSeparator: { " ._-".contains($0) }).map(String.init)
    }

    private var groups: [Group] {
        let q = trimmed
        let all = matches
        guard !all.isEmpty else { return [] }
        let full = all.filter { $0.label.lowercased().hasPrefix(q) }
        let word = all.filter { item in !full.contains { $0.id == item.id } && Self.words(item.label).contains { $0.hasPrefix(q) } }
        var hits = Array((full + word).prefix(Self.topHitMax))
        if hits.isEmpty { hits = Array(all.prefix(1)) }
        let rest = all.filter { item in !hits.contains { $0.id == item.id } }
        var result = [Group(id: "top", title: "Top Hit", items: hits, limit: Self.topHitMax)]
        let apps = rest.filter { $0.kind == .app }
        let folders = rest.filter { $0.kind == .folder }
        if !apps.isEmpty { result.append(Group(id: "apps", title: "Apps", items: apps, limit: Self.sectionRows)) }
        if !folders.isEmpty { result.append(Group(id: "folders", title: "Folders", items: folders, limit: Self.sectionRows)) }
        return result
    }

    private func section(_ group: Group) -> some View {
        let more = group.items.count > group.limit
        let isExpanded = expanded.contains(group.id)
        let shown = more && !isExpanded ? Array(group.items.prefix(group.limit)) : group.items
        return Section {
            ForEach(shown) { row($0) }
        } header: {
            HStack {
                Text(group.title)
                Spacer()
                if more {
                    Button(isExpanded ? String(localized: "Show Less") : String(localized: "Show More")) {
                        withAnimation {
                            if isExpanded { expanded.remove(group.id) } else { expanded.insert(group.id) }
                        }
                    }
                    .font(.subheadline)
                    .textCase(nil)
                }
            }
        }
    }

    private func row(_ item: Item) -> some View {
        Button { open(item) } label: {
            HStack(spacing: 12) {
                ItemIcon(item: item, fixedSide: 36, cornerRatio: homeIconCorner)
                    .accessibilityHidden(true)
                Text(item.label)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if item.kind == .app && !item.isSystem {
                    StackyardIcon("external", size: 14)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                } else if item.kind == .folder {
                    StackyardIcon("forward", size: 14)
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
        }
        .accessibilityLabel(item.label)
    }
}
