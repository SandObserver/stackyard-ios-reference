import SwiftUI
import UIKit

/// The system slider with tick marks that catch the thumb only when it is
/// close, as in iOS Settings. SwiftUI's ticks allow tick values only.
struct TickSlider: UIViewRepresentable {
    @Binding var value: Double
    let ticks: [Float]
    let minimumImage: String
    let maximumImage: String

    func makeUIView(context: Context) -> UISlider {
        let slider = UISlider()
        slider.trackConfiguration = UISlider.TrackConfiguration(allowsTickValuesOnly: false, ticks: ticks.map { .init(position: $0) })
        slider.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        return slider
    }

    func updateUIView(_ slider: UISlider, context: Context) {
        context.coordinator.parent = self
        if abs(Double(slider.value) - value) > 0.0001 { slider.value = Float(value) }
        slider.isEnabled = context.environment.isEnabled
        let traits = UITraitCollection(userInterfaceStyle: context.environment.colorScheme == .dark ? .dark : .light)
        let color = UIColor.label.resolvedColor(with: traits)
        if context.coordinator.imageColor != color {
            context.coordinator.imageColor = color
            let config = UIImage.SymbolConfiguration(hierarchicalColor: color)
            slider.minimumValueImage = UIImage(named: minimumImage)?.applyingSymbolConfiguration(config)
            slider.maximumValueImage = UIImage(named: maximumImage)?.applyingSymbolConfiguration(config)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject {
        var parent: TickSlider
        var imageColor: UIColor?
        init(parent: TickSlider) { self.parent = parent }

        @objc func changed(_ slider: UISlider) {
            parent.value = Double(slider.value)
        }
    }
}
