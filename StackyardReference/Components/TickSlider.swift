import SwiftUI
import UIKit

/// The system slider with tick marks that catch the thumb only when it is
/// close, as in iOS Settings. SwiftUI's ticks allow tick values only.
/// An end image bounces once each time the thumb is dragged to its end.
struct TickSlider: UIViewRepresentable {
    @Binding var value: Double
    var range: ClosedRange<Float> = 0...1
    var ticks: [Float] = []
    let minimumImage: String
    let maximumImage: String
    var minimumEffect: BounceSymbolEffect = .bounce
    var maximumEffect: BounceSymbolEffect = .bounce

    func makeUIView(context: Context) -> UISlider {
        let slider = UISlider()
        slider.minimumValue = range.lowerBound
        slider.maximumValue = range.upperBound
        if !ticks.isEmpty {
            slider.trackConfiguration = UISlider.TrackConfiguration(allowsTickValuesOnly: false, ticks: ticks.map { .init(position: $0) })
        }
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
        context.coordinator.arrive(in: slider)
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject {
        var parent: TickSlider
        var imageColor: UIColor?
        private var atEnd: Float?

        init(parent: TickSlider) { self.parent = parent }

        @objc func changed(_ slider: UISlider) {
            parent.value = Double(slider.value)
            arrive(in: slider)
        }

        func arrive(in slider: UISlider) {
            let value = slider.value
            let end: Float? = value <= slider.minimumValue ? slider.minimumValue
                : value >= slider.maximumValue ? slider.maximumValue : nil
            defer { atEnd = end }
            guard let end, end != atEnd, slider.isTracking, !UIAccessibility.isReduceMotionEnabled else { return }
            let isMinimum = end == slider.minimumValue
            let image = isMinimum ? slider.minimumValueImage : slider.maximumValueImage
            guard let view = Self.imageView(showing: image, in: slider) else { return }
            view.addSymbolEffect(isMinimum ? parent.minimumEffect : parent.maximumEffect, options: .nonRepeating)
        }

        private static func imageView(showing image: UIImage?, in view: UIView) -> UIImageView? {
            guard let image else { return nil }
            for sub in view.subviews {
                if let imageView = sub as? UIImageView, imageView.image === image { return imageView }
                if let found = imageView(showing: image, in: sub) { return found }
            }
            return nil
        }
    }
}
