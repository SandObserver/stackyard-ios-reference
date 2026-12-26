import SwiftUI

/// Search over the blurred home screen, the phone layout of Stackyard's
/// spotlight: results from the top, the field at the bottom.
struct HomeSearch: View {
    let close: () -> Void
    @Environment(ConfigStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.openStackyardSettings) private var openSettings
    @Environment(\.openFolder) private var openFolder
    @State private var query = ""
    @State private var expanded: Set<String> = []
    @FocusState private var focused: Bool

    private static let topHitMax = 4
    private static let sectionRows = 4

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                results
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
            .background {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { dismiss() }
            }
            field
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { dismiss() }
        .onAppear { focused = true }
    }

    private var field: some View {
        HStack(spacing: 8) {
            Image("sy-search")
                .resizable()
                .scaledToFit()
                .frame(width: 20, height: 20)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search…", text: $query)
                .focused($focused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit { if let first = matches.first { open(first) } }
                .accessibilityLabel("Search apps and folders")
            Button {
                if query.isEmpty { dismiss() } else { query = "" }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(query.isEmpty ? "Close" : "Clear")
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .frame(minHeight: 52)
        .homeGlass(Capsule())
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .padding(.bottom, 12)
    }

    @ViewBuilder private var results: some View {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        if q.isEmpty {
            EmptyView()
        } else if matches.isEmpty {
            Text("No results")
                .font(.body)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
        } else {
            VStack(alignment: .leading, spacing: 20) {
                ForEach(groups(q), id: \.key) { group in
                    section(group)
                }
            }
        }
    }

    private struct Group {
        let key: String
        let title: String
        let items: [Item]
        let tiles: Bool
        let limit: Int
    }

    /// Items whose name contains the query; on phones, those with a word that
    /// starts with it win when there are any. Same as the web.
    private var matches: [Item] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        let all = store.config.items.filter { $0.kind == .app || $0.kind == .folder }
        let found = all.filter { $0.label.lowercased().contains(q) }
        let starts = found.filter { Self.words($0.label).contains { $0.hasPrefix(q) } }
        return starts.isEmpty ? found : starts
    }

    private static func words(_ label: String) -> [String] {
        label.lowercased().split(whereSeparator: { " ._-".contains($0) }).map(String.init)
    }

    private func groups(_ q: String) -> [Group] {
        let all = matches
        let full = all.filter { $0.label.lowercased().hasPrefix(q) }
        let word = all.filter { item in !full.contains { $0.id == item.id } && Self.words(item.label).contains { $0.hasPrefix(q) } }
        var hits = Array((full + word).prefix(Self.topHitMax))
        if hits.isEmpty { hits = Array(all.prefix(1)) }
        let rest = all.filter { item in !hits.contains { $0.id == item.id } }
        var result = [Group(key: "top", title: "Top Hit", items: hits, tiles: hits.count > 1, limit: Self.topHitMax)]
        let apps = rest.filter { $0.kind == .app }
        let folders = rest.filter { $0.kind == .folder }
        if !apps.isEmpty { result.append(Group(key: "apps", title: "Apps", items: apps, tiles: false, limit: Self.sectionRows)) }
        if !folders.isEmpty { result.append(Group(key: "folders", title: "Folders", items: folders, tiles: false, limit: Self.sectionRows)) }
        return result
    }

    @ViewBuilder private func section(_ group: Group) -> some View {
        let more = group.items.count > group.limit
        let shown = more && !expanded.contains(group.key) ? Array(group.items.prefix(group.limit)) : group.items
        VStack(alignment: .leading, spacing: 8) {
            Text(group.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            if group.tiles {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(shown) { item in tile(item) }
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(shown) { item in row(item) }
                }
                .homeGlass(RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            if more {
                Button(expanded.contains(group.key) ? "Show Less" : "Show More") {
                    withAnimation {
                        if expanded.contains(group.key) { expanded.remove(group.key) } else { expanded.insert(group.key) }
                    }
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
            }
        }
    }

    private func tile(_ item: Item) -> some View {
        Button { open(item) } label: {
            VStack(spacing: 6) {
                icon(item, side: 60)
                Text(item.label)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .frame(maxWidth: 76)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.label)
    }

    private func row(_ item: Item) -> some View {
        Button { open(item) } label: {
            HStack(spacing: 12) {
                icon(item, side: 36)
                Text(item.label)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if item.kind == .app && !item.isSystem {
                    Image(systemName: "arrow.up.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.label)
    }

    private func icon(_ item: Item, side: CGFloat) -> some View {
        ItemIcon(item: item, fixedSide: side, cornerRatio: homeIconCorner)
            .accessibilityHidden(true)
    }

    private func dismiss() {
        focused = false
        close()
    }

    private func open(_ item: Item) {
        dismiss()
        switch item.kind {
        case .folder:
            openFolder(item)
        case .app:
            if item.isSystem {
                openSettings()
            } else if let href = item.href, let url = URL(string: href) {
                openURL(url)
            }
        case .widget:
            break
        }
    }
}
