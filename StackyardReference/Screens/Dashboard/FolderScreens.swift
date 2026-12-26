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
                ForEach(children) { item in
                    ItemRow(item: item, editing: $editing, actions: actions)
                }
                .onMove { source, destination in
                    store.config.reorderChildren(of: folderID, from: source, to: destination)
                }
            } footer: {
                Group {
                    Text(children.count == 1 ? "1 app" : "\(children.count) apps")
                }
                .foregroundStyle(Color.accessibleSecondary)
            }
            Section {
                Button { addingApps = true } label: { Label("Add Apps", image: "sy-plus") }
            }
        }
        .navigationTitle(folder?.label ?? "Folder")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if let folder {
                    Button { editing = .edit(folder) } label: { Label("Edit Folder", image: "sy-edit") }
                }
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
}

/// Multi-select list with trailing checkmarks, as Stackyard's Add Apps screen.
struct AddAppsSheet: View {
    let folderID: String
    @Environment(ConfigStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<String> = []

    var body: some View {
        let apps = store.config.appsOutsideFolders

        NavigationStack {
            List {
                if apps.isEmpty {
                    ContentUnavailableView("No apps available", image: "sy-app")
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
                                StackyardIcon("check")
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
                row(title: "Dashboard", icon: "dashboard", folderID: nil, current: current)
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
                Label { Text(title) } icon: { StackyardIcon(icon) }
                    .foregroundStyle(.primary)
                Spacer()
                if isCurrent {
                    StackyardIcon("check")
                        .fontWeight(.semibold)
                        .foregroundStyle(.tint)
                }
            }
        }
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}
