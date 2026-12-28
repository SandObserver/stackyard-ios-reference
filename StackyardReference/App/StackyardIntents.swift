import AppIntents
import Foundation

struct TileEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "App")
    static let defaultQuery = TileQuery()

    let id: String
    let name: String
    let href: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(URL(string: href)?.host() ?? href)")
    }

    private static let key = "intents.tiles"

    static func save(_ entries: [SpotlightIndex.Entry]) {
        let list = entries.map { ["id": $0.id, "name": $0.name, "href": $0.href] }
        UserDefaults.standard.set(list, forKey: key)
        TileShortcuts.updateAppShortcutParameters()
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
        TileShortcuts.updateAppShortcutParameters()
    }

    static var all: [TileEntity] {
        let list = UserDefaults.standard.array(forKey: key) as? [[String: String]] ?? []
        return list.compactMap { row in
            guard let id = row["id"], let name = row["name"], let href = row["href"] else { return nil }
            return TileEntity(id: id, name: name, href: href)
        }
    }
}

struct TileQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [TileEntity] {
        TileEntity.all.filter { identifiers.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [TileEntity] {
        TileEntity.all.filter { $0.name.localizedStandardContains(string) }
    }

    func suggestedEntities() async throws -> [TileEntity] {
        TileEntity.all
    }
}

struct OpenTileIntent: AppIntent {
    static let title: LocalizedStringResource = "Open App"
    static let description = IntentDescription("Opens an app from your dashboard.")

    @Parameter(title: "App")
    var tile: TileEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$tile)")
    }

    func perform() async throws -> some IntentResult & OpensIntent {
        guard let url = URL(string: tile.href) else { return .result() }
        return .result(opensIntent: OpenURLIntent(url))
    }
}

struct SearchDashboardIntent: AppIntent {
    static let title: LocalizedStringResource = "Search Dashboard"
    static let description = IntentDescription("Opens Stackyard with search ready to type.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        QuickActionInbox.shared.pending = .search
        return .result()
    }
}

struct OpenSettingsIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Settings"
    static let description = IntentDescription("Opens Stackyard's Settings.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        QuickActionInbox.shared.pending = .settings
        return .result()
    }
}

struct TileShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SearchDashboardIntent(),
            phrases: ["Search \(.applicationName)", "Search my dashboard in \(.applicationName)"],
            shortTitle: "Search",
            systemImageName: "magnifyingglass"
        )
        AppShortcut(
            intent: OpenTileIntent(),
            phrases: ["Open \(\.$tile) in \(.applicationName)", "Open \(\.$tile) with \(.applicationName)"],
            shortTitle: "Open App",
            systemImageName: "square.grid.2x2"
        )
        AppShortcut(
            intent: OpenSettingsIntent(),
            phrases: ["Open \(.applicationName) Settings"],
            shortTitle: "Settings",
            systemImageName: "gearshape"
        )
    }
}
