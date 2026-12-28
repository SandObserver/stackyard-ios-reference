import Foundation
import Observation

@Observable
final class PowerState {
    static let shared = PowerState()

    private(set) var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @ObservationIgnored private var observer: NSObjectProtocol?

    private init() {
        observer = NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
        }
    }

    static func poll(_ interval: Duration) async {
        try? await Task.sleep(for: ProcessInfo.processInfo.isLowPowerModeEnabled ? interval * 2 : interval)
    }
}
