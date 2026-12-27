import SwiftUI

struct FolderScreen: View {
    let folderID: String
    let actions: RowActions
    @Environment(ConfigStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var editing: EditorTarget?
    @State private var addingApps = false

    var body: some View {
        let folder = store.config.item(folderID)
        let children = store.config.children(of: folderID)

        List {
            Section {
                ForEach(Array(children.enumerated()), id: \.element.id) { index, item in
                    ItemRow(item: item, editing: $editing, actions: actions, move: move(at: index, of: children.count))
                }
                .onMove { source, destination in
                    store.config.reorderChildren(of: folderID, from: source, to: destination)
                }
            } footer: {
                Text("\(children.count) apps").foregroundStyle(Color.accessibleSecondary)
            }
            Section {
                Button { addingApps = true } label: { Label("Add Apps", systemImage: "plus") }
            }
        }
        .navigationTitle(folder?.label ?? String(localized: "Folder"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if let folder {
                    Button { editing = .edit(folder) } label: { Label("Rename", systemImage: "pencil") }
                }
            }
            ToolbarSpacer(.fixed, placement: .primaryAction)
            ToolbarItem(placement: .primaryAction) {
                EditButton().disabled(children.count < 2)
            }
        }
        .sheet(item: $editing) { target in
            ItemEditor(target: target)
        }
        .sheet(isPresented: $addingApps) {
            AddAppsSheet(folderID: folderID)
        }
        .onChange(of: folder == nil) { _, deleted in
            if deleted { dismiss() }
        }
    }

    private func move(at index: Int, of count: Int) -> RowMove {
        var move = RowMove()
        if index > 0 {
            move.up = { store.config.reorderChildren(of: folderID, from: [index], to: index - 1) }
        }
        if index < count - 1 {
            move.down = { store.config.reorderChildren(of: folderID, from: [index], to: index + 2) }
        }
        return move
    }
}

/// Multi-select list with trailing checkmarks, as Stackyard's Add Apps screen.
struct AddAppsSheet: View {
    let folderID: String
    @Environment(ConfigStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<String> = []

    var body: some View {
        let folder = store.config.items.first { $0.id == folderID }
        let apps = folder.map { f in store.config.folderCandidates(for: f).filter { !f.children.contains($0.id) } } ?? []

        NavigationStack {
            List {
                if apps.isEmpty {
                    ContentUnavailableView("No Apps Available", systemImage: "app")
                }
                ForEach(apps) { app in
                    let isSelected = selected.contains(app.id)
                    Button {
                        if isSelected { selected.remove(app.id) } else { selected.insert(app.id) }
                    } label: {
                        HStack(spacing: 12) {
                            ItemIcon(item: app)
                            Text(app.label)
                                .foregroundStyle(.primary)
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .navigationTitle("Add Apps")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", role: .confirm) {
                        for app in apps where selected.contains(app.id) {
                            store.config.move(app.id, toFolder: folderID)
                        }
                        dismiss()
                    }
                    .disabled(selected.isEmpty)
                }
            }
        }
    }
}

struct MoveToFolderSheet: View {
    let itemID: String
    @Environment(ConfigStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let current = store.config.folder(containing: itemID)?.id

        NavigationStack {
            List {
                row(title: String(localized: "Dashboard"), icon: "square.grid.2x2", folderID: nil, current: current)
                ForEach(store.config.folders) { folder in
                    row(title: folder.label, icon: "folder", folderID: folder.id, current: current)
                }
            }
            .navigationTitle("Move to Folder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(title: String, icon: String, folderID: String?, current: String?) -> some View {
        let isCurrent = folderID == current
        return Button {
            withAnimation { store.config.move(itemID, toFolder: folderID) }
            dismiss()
        } label: {
            HStack {
                Label { Text(title) } icon: { Image(systemName: icon) }
                    .foregroundStyle(.primary)
                Spacer()
                if isCurrent {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(.tint)
                }
            }
        }
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

/// Checkmarks for the apps in a folder. Order follows the dashboard.
struct FolderAppsScreen: View {
    @Binding var children: [String]
    let candidates: [Item]

    var body: some View {
        List {
            if candidates.isEmpty {
                ContentUnavailableView("No Apps Available", systemImage: "app")
            }
            ForEach(candidates) { app in
                let isSelected = children.contains(app.id)
                Button {
                    if isSelected { children.removeAll { $0 == app.id } } else { children.append(app.id) }
                } label: {
                    HStack(spacing: 12) {
                        ItemIcon(item: app)
                        Text(app.label.isEmpty ? String(localized: "Untitled") : app.label)
                            .foregroundStyle(.primary)
                        Spacer()
                        if isSelected {
                            Image(systemName: "checkmark")
                                .fontWeight(.semibold)
                                .foregroundStyle(.tint)
                        }
                    }
                }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .navigationTitle("Apps")
        .navigationBarTitleDisplayMode(.inline)
    }
}
