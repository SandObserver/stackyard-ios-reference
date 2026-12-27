import SwiftUI

/// The system switch in its default green, under a teal app tint.
struct GreenSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration)
            .toggleStyle(.switch)
            .tint(.green)
    }
}

extension ToggleStyle where Self == GreenSwitch {
    static var greenSwitch: GreenSwitch { GreenSwitch() }
}
