import CryptoKit
import Foundation
import Synchronization
import UIKit

/// The last dashboard, icons, wallpaper and widget answers from one server,
/// kept on the phone so the next launch opens on them.
nonisolated final class LaunchCache: Sendable {
    private let folder: URL
    private let widgets = Mutex<[String: Data]?>(nil)
    private let images = Mutex<[String: UIImage]>([:])
    private let icons = Mutex<[String: UIImage?]>([:])
    private let writes = DispatchQueue(label: "launch-cache", qos: .utility)

    /// The cache of the server this launch shows. Read by views that have no client yet.
    static let current = Mutex<LaunchCache?>(nil)

    init(server: URL) {
        let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        folder = root.appending(path: "launch/\(Self.hash(server.absoluteString))", directoryHint: .isDirectory)
    }

    static func hash(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    func remove() {
        widgets.withLock { $0 = [:] }
        images.withLock { $0 = [:] }
        icons.withLock { $0 = [:] }
        let folder = folder
        writes.async { try? FileManager.default.removeItem(at: folder) }
    }

    // MARK: Files

    private func read(_ name: String) -> Data? {
        try? Data(contentsOf: folder.appending(path: name))
    }

    private func write(_ data: Data, _ name: String) {
        write(name) { data }
    }

    private func write(_ name: String, _ data: @escaping @Sendable () -> Data?) {
        let folder = folder
        writes.async {
            guard let data = data() else { return }
            try? FileManager.default.createDirectory(at: folder.appending(path: name).deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: folder.appending(path: name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    // MARK: Dashboard

    nonisolated struct Snapshot: Codable, Sendable {
        var config: StackyardConfig
        var badges: [String: Badge] = [:]
        var unhealthy: [String] = []

        nonisolated struct Badge: Codable, Sendable {
            var value: Double?
            var values: [Double]?
            var failed: Bool
        }
    }

    func snapshot() -> Snapshot? {
        read("dashboard.json").flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
    }

    func save(_ snapshot: Snapshot) {
        if let data = try? JSONEncoder().encode(snapshot) { write(data, "dashboard.json") }
    }

    // MARK: Widget answers

    static func key(_ id: String, _ endpoint: String?, _ query: [String: String] = [:]) -> String {
        ([id, endpoint ?? ""] + query.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }).joined(separator: "|")
    }

    private func loadedWidgets(_ all: inout [String: Data]?) -> [String: Data] {
        if all == nil {
            all = read("widgets.json").flatMap { try? JSONDecoder().decode([String: Data].self, from: $0) } ?? [:]
        }
        return all ?? [:]
    }

    func widget(_ key: String) -> Data? {
        widgets.withLock { loadedWidgets(&$0)[key] }
    }

    func saveWidget(_ data: Data, _ key: String) {
        let snapshot: [String: Data]? = widgets.withLock { all in
            var current = loadedWidgets(&all)
            guard current[key] != data else { return nil }
            current[key] = data
            all = current
            return current
        }
        if let snapshot, let encoded = try? JSONEncoder().encode(snapshot) { write(encoded, "widgets.json") }
    }

    // MARK: Images

    private func image(named name: String) -> UIImage? {
        if let hit = images.withLock({ $0[name] }) { return hit }
        guard let data = read(name), let image = UIImage(data: data) else { return nil }
        images.withLock { $0[name] = image }
        return image
    }

    func icon(_ raw: String) -> UIImage? {
        if let known = icons.withLock({ $0[raw] }) { return known }
        let found = image(named: "icons/\(Self.hash(raw))")
        icons.withLock { $0[raw] = .some(found) }
        return found
    }

    func saveIcon(_ image: UIImage, raw: String) {
        let name = "icons/\(Self.hash(raw))"
        images.withLock { $0[name] = image }
        icons.withLock { $0[raw] = .some(image) }
        write(name) { image.pngData() }
    }

    func wallpaper(_ key: String) -> UIImage? { image(named: "wallpaper/\(Self.hash(key))") }

    /// Keeps only the newest wallpaper in memory.
    func saveWallpaper(_ image: UIImage, key: String) {
        let name = "wallpaper/\(Self.hash(key))"
        images.withLock { all in
            for old in all.keys where old.hasPrefix("wallpaper/") { all[old] = nil }
            all[name] = image
        }
        write(name) { image.heicData() ?? image.pngData() }
    }
}
