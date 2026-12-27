import Foundation
import Testing
@testable import StackyardReference

@MainActor
struct LaunchCacheTests {
    let server = URL(string: "http://launch-cache-test-\(UUID().uuidString).local")!

    @Test func `widget keys ignore query order`() {
        #expect(LaunchCache.key("w1", "system", ["b": "2", "a": "1"]) == LaunchCache.key("w1", "system", ["a": "1", "b": "2"]))
        #expect(LaunchCache.key("w1", nil) != LaunchCache.key("w1", "map"))
    }

    @Test func `widget answers survive a new cache for the same server`() async throws {
        let cache = LaunchCache(server: server)
        defer { cache.remove() }
        cache.saveWidget(Data("{\"temp\":3}".utf8), LaunchCache.key("weather-1", "weather"))
        try await Task.sleep(for: .milliseconds(300))
        let reopened = LaunchCache(server: server)
        #expect(reopened.widget(LaunchCache.key("weather-1", "weather")) == Data("{\"temp\":3}".utf8))
    }

    @Test func `the dashboard snapshot round-trips`() async throws {
        let cache = LaunchCache(server: server)
        defer { cache.remove() }
        let config = try ConfigStore.load(from: .main)
        cache.save(LaunchCache.Snapshot(config: config, badges: ["app-1": .init(value: 4, values: nil, failed: false)], unhealthy: ["app-2"]))
        try await Task.sleep(for: .milliseconds(300))
        let saved = try #require(LaunchCache(server: server).snapshot())
        #expect(saved.config == config)
        #expect(saved.badges["app-1"]?.value == 4)
        #expect(saved.unhealthy == ["app-2"])
    }

    @Test func `removing the cache forgets everything`() async throws {
        let cache = LaunchCache(server: server)
        cache.saveWidget(Data("1".utf8), "k")
        try await Task.sleep(for: .milliseconds(300))
        cache.remove()
        try await Task.sleep(for: .milliseconds(300))
        #expect(LaunchCache(server: server).widget("k") == nil)
        #expect(LaunchCache(server: server).snapshot() == nil)
    }
}
