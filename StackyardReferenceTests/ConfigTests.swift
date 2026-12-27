import Foundation
import Testing
@testable import StackyardReference

struct ConfigTests {
    let config: StackyardConfig

    init() throws {
        config = try ConfigStore.load(from: .main)
    }

    @Test func `demo config decodes in the current format`() {
        #expect(config.schemaVersion == 12)
        #expect(config.items.count == 33)
        #expect(config.dockItems.map(\.id) == ["app-jellyfin", "app-portainer", "app-hass", "settings"])
    }

    @Test func `encoding keeps every key of the file`() throws {
        let url = try #require(Bundle.main.url(forResource: "DemoConfig", withExtension: "json"))
        let original = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
        let reencoded = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(config))
        #expect(reencoded == original)
    }

    @Test func `a full dock refuses another app`() throws {
        var config = config
        let app = try #require(config.pageItems.first { $0.kind == .app })
        #expect(throws: DockError.full(max: 4)) {
            try config.setDocked(app.id, true)
        }
        try config.setDocked("app-hass", false)
        try config.setDocked(app.id, true)
        #expect(config.item(app.id)?.isDocked == true)
    }

    @Test func `deleting an app removes it from its folder`() {
        var config = config
        config.delete("app-sonarr")
        #expect(config.item("app-sonarr") == nil)
        #expect(!config.children(of: "folder-media").map(\.id).contains("app-sonarr"))
    }

    @Test func `deleting a folder keeps its apps on the page`() {
        var config = config
        config.delete("folder-downloads")
        let pageIDs = config.pageItems.map(\.id)
        #expect(pageIDs.contains("app-qbittorrent"))
        #expect(pageIDs.contains("app-sabnzbd"))
    }

    @Test func `moving into a folder undocks and leaves the old folder`() {
        var config = config
        config.move("app-jellyfin", toFolder: "folder-media")
        #expect(config.item("app-jellyfin")?.isDocked == false)
        config.move("app-jellyfin", toFolder: "folder-downloads")
        #expect(!config.children(of: "folder-media").map(\.id).contains("app-jellyfin"))
        #expect(config.children(of: "folder-downloads").last?.id == "app-jellyfin")
        config.move("app-jellyfin", toFolder: nil)
        #expect(config.folder(containing: "app-jellyfin") == nil)
    }

    @Test func `reordering the dock moves no other item`() {
        var config = config
        let others = config.items.filter { !$0.isDocked }.map(\.id)
        config.reorder(config.dockItems, from: [0], to: 4)
        #expect(config.dockItems.map(\.id) == ["app-portainer", "app-hass", "settings", "app-jellyfin"])
        #expect(config.items.filter { !$0.isDocked }.map(\.id) == others)
    }

    @Test(arguments: [
        ([0], 3, ["b", "c", "a", "d"]),
        ([3], 0, ["d", "a", "b", "c"]),
        ([1, 2], 4, ["a", "d", "b", "c"]),
        ([2], 2, ["a", "b", "c", "d"]),
    ])
    func `moveElements matches the SwiftUI move`(source: [Int], destination: Int, expected: [String]) {
        var letters = ["a", "b", "c", "d"]
        letters.moveElements(fromOffsets: IndexSet(source), toOffset: destination)
        #expect(letters == expected)
    }

    @Test(arguments: [
        (nil, nil, LabelsMode.desktop),
        (true, true, .always),
        (false, true, .phone),
        (false, false, .never),
    ] as [(Bool?, Bool?, LabelsMode)])
    func `app names mode reads like Stackyard`(desktop: Bool?, ios: Bool?, expected: LabelsMode) {
        var block: [String: JSONValue] = [:]
        if let desktop { block["desktop"] = .bool(desktop) }
        if let ios { block["ios"] = .bool(ios) }
        let settings = ConfigSettings(raw: block.isEmpty ? [:] : ["showLabels": .object(block)])
        #expect(settings.labelsMode == expected)
    }

    @Test(arguments: LabelsMode.allCases)
    func `app names mode survives a write`(mode: LabelsMode) {
        var settings = ConfigSettings()
        settings.labelsMode = mode
        #expect(settings.labelsMode == mode)
    }

    @Test func `changing the health check type clears the old target`() {
        var item = Item.new(.app)
        item.healthCheckEnabled = true
        item.writeHealthCheck(kind: .ping, container: "", ping: "http://10.0.0.5:80", guest: 0)
        #expect(item.healthCheckKind == .ping)
        item.writeHealthCheck(kind: .container, container: "sonarr", ping: "http://10.0.0.5:80", guest: 7)
        #expect(item.healthCheckKind == .container)
        #expect(item.healthCheckPing.isEmpty)
        #expect(item.healthCheckContainer == "sonarr")
        #expect(item.proxmoxGuest == 0)
    }

    @Test func `search matches labels across folders`() {
        #expect(config.matching("son", filter: .all).map(\.id) == ["app-sonarr"])
        #expect(config.matching("", filter: .folders).count == 2)
    }
}
