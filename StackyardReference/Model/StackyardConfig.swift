import Foundation

nonisolated enum DockError: Error, Equatable {
    case full(max: Int)
}

nonisolated enum ItemFilter: String, CaseIterable, Identifiable, Sendable {
    case all, apps, widgets, folders
    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: String(localized: "All")
        case .apps: String(localized: "Apps")
        case .widgets: String(localized: "Widgets")
        case .folders: String(localized: "Folders")
        }
    }

    func admits(_ item: Item) -> Bool {
        switch self {
        case .all: true
        case .apps: item.kind == .app
        case .widgets: item.kind == .widget
        case .folders: item.kind == .folder
        }
    }
}

/// Stackyard's whole config file: `_schemaVersion`, `_schemaMinor`,
/// `settings` and `items`. Other top-level keys are kept.
nonisolated struct StackyardConfig: Codable, Hashable, Sendable {
    static let dockMax = 4

    var settings: ConfigSettings
    var items: [Item]
    private var rest: [String: JSONValue]

    init(settings: ConfigSettings = ConfigSettings(), items: [Item] = [], rest: [String: JSONValue] = [:]) {
        self.settings = settings
        self.items = items
        self.rest = rest
    }

    init(from decoder: any Decoder) throws {
        var raw = try decoder.singleValueContainer().decode([String: JSONValue].self)
        let data = try JSONEncoder().encode(raw["items"] ?? .array([]))
        items = try JSONDecoder().decode([Item].self, from: data)
        settings = ConfigSettings(raw: raw["settings"]?.objectValue ?? [:])
        raw["items"] = nil
        raw["settings"] = nil
        rest = raw
    }

    func encode(to encoder: any Encoder) throws {
        var raw = rest
        raw["settings"] = .object(settings.raw)
        raw["items"] = .array(items.map { .object($0.raw) })
        var container = encoder.singleValueContainer()
        try container.encode(raw)
    }

    var schemaVersion: Int { Int(rest["_schemaVersion"]?.doubleValue ?? 1) }

    /// The server's revision. A save must send the one it last read.
    var rev: Int? {
        get { rest["_rev"]?.doubleValue.map { Int($0) } }
        set { rest["_rev"] = newValue.map { .number(Double($0)) } }
    }

    // MARK: Reading

    func item(_ id: String) -> Item? {
        items.first { $0.id == id }
    }

    private var idsInFolders: Set<String> {
        Set(items.filter { $0.kind == .folder }.flatMap(\.children))
    }

    var dockItems: [Item] {
        items.filter(\.isDocked)
    }

    /// Items on the dashboard itself: not in the Dock and not inside a folder.
    var pageItems: [Item] {
        let nested = idsInFolders
        return items.filter { !$0.isDocked && !nested.contains($0.id) }
    }

    func children(of folderID: String) -> [Item] {
        (item(folderID)?.children ?? []).compactMap { item($0) }
    }

    func folder(containing id: String) -> Item? {
        items.first { $0.kind == .folder && $0.children.contains(id) }
    }

    var folders: [Item] {
        items.filter { $0.kind == .folder }
    }

    /// Apps that can go into a folder: apps not already inside one.
    func matching(_ query: String, filter: ItemFilter) -> [Item] {
        let needle = query.trimmingCharacters(in: .whitespaces)
        return items.filter { item in
            filter.admits(item) && (needle.isEmpty
                || item.label.localizedStandardContains(needle)
                || (item.href ?? "").localizedStandardContains(needle)
                || (item.widgetType ?? "").localizedStandardContains(needle))
        }
    }

    // MARK: Editing

    var dockIsFull: Bool { dockItems.count >= Self.dockMax }

    mutating func setDocked(_ id: String, _ docked: Bool) throws(DockError) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        if docked, !items[index].isDocked, dockItems.count >= Self.dockMax {
            throw .full(max: Self.dockMax)
        }
        items[index].isDocked = docked
    }

    /// Saves an edited or new item. A new item goes to the end of the page,
    /// or into the given folder.
    mutating func save(_ item: Item, inFolder folderID: String? = nil) {
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index] = item
        } else {
            items.append(item)
            if let folderID { move(item.id, toFolder: folderID) }
        }
    }

    /// Removes an item. Apps inside a deleted folder stay on the dashboard.
    mutating func delete(_ id: String) {
        items.removeAll { $0.id == id }
        for index in items.indices where items[index].kind == .folder {
            items[index].children.removeAll { $0 == id }
        }
    }

    /// Moves an item into a folder, or out to the page when `folderID` is nil.
    /// Apps a folder can hold: every undocked app, plus its current members.
    func folderCandidates(for folder: Item) -> [Item] {
        let members = Set(folder.children)
        return items.filter { $0.kind == .app && (!$0.isDocked || members.contains($0.id)) }
    }

    /// Takes the folder's children out of every other folder and the Dock.
    mutating func claimChildren(of folderID: String) {
        guard let folder = items.first(where: { $0.id == folderID }) else { return }
        let claimed = Set(folder.children)
        for index in items.indices {
            if items[index].kind == .folder, items[index].id != folderID {
                items[index].children.removeAll { claimed.contains($0) }
            }
            if claimed.contains(items[index].id) { items[index].isDocked = false }
        }
    }

    mutating func move(_ id: String, toFolder folderID: String?) {
        for index in items.indices where items[index].kind == .folder {
            items[index].children.removeAll { $0 == id }
        }
        guard let folderID, let index = items.firstIndex(where: { $0.id == folderID }) else { return }
        items[index].children.append(id)
        if let moved = items.firstIndex(where: { $0.id == id }) {
            items[moved].isDocked = false
        }
    }

    /// Reorders one visible list (the Dock or the page) without moving any
    /// other item in the file.
    mutating func reorder(_ visible: [Item], from source: IndexSet, to destination: Int) {
        var ids = visible.map(\.id)
        ids.moveElements(fromOffsets: source, toOffset: destination)
        let slots = items.indices.filter { ids.contains(items[$0].id) }
        let byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for (slot, id) in zip(slots, ids) {
            if let item = byID[id] { items[slot] = item }
        }
    }

    mutating func reorderChildren(of folderID: String, from source: IndexSet, to destination: Int) {
        guard let index = items.firstIndex(where: { $0.id == folderID }) else { return }
        items[index].children.moveElements(fromOffsets: source, toOffset: destination)
    }
}

nonisolated extension Array {
    /// Same result as SwiftUI's `move(fromOffsets:toOffset:)`.
    mutating func moveElements(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.map { self[$0] }
        var kept = enumerated().filter { !source.contains($0.offset) }.map(\.element)
        let insertAt = destination - source.count(in: 0..<destination)
        kept.insert(contentsOf: moving, at: insertAt)
        self = kept
    }
}
