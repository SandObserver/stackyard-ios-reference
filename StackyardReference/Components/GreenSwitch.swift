import SwiftUI

/// The system switch in the web's success green, under a teal app tint.
struct GreenSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration)
            .toggleStyle(.switch)
            .tint(Color.switchOn)
    }
}

extension ToggleStyle where Self == GreenSwitch {
    static var greenSwitch: GreenSwitch { GreenSwitch() }
}
