import Foundation
import Observation

/// Owns the config the screens read and edit. Today it loads the bundled demo
/// file; a server client would replace `load` and add a save.
@Observable
final class ConfigStore {
    var config: StackyardConfig

    init(config: StackyardConfig) {
        self.config = config
    }

    static func demo() -> ConfigStore {
        ConfigStore(config: (try? load(from: Bundle.main)) ?? StackyardConfig())
    }

    nonisolated static func load(from bundle: Bundle) throws -> StackyardConfig {
        guard let url = bundle.url(forResource: "DemoConfig", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode(StackyardConfig.self, from: Data(contentsOf: url))
    }

    func backupData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(config)
    }
}
