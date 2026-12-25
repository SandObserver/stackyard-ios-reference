import SwiftUI

@main
struct StackyardReferenceApp: App {
    @AppStorage("stackyardAccent") private var stackyardAccent = false

    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(stackyardAccent ? .stackyardAccent : nil)
        }
    }
}

extension Color {
    static let stackyardAccent = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x00 / 255, green: 0xD2 / 255, blue: 0xE0 / 255, alpha: 1)
            : UIColor(red: 0x00 / 255, green: 0x71 / 255, blue: 0xA4 / 255, alpha: 1)
    })
}
