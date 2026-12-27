import SwiftUI
import UIKit

/// The system page control. Tapping beside the current page or scrubbing
/// along the dots changes the page.
struct PageControl: UIViewRepresentable {
    let count: Int
    @Binding var page: Int?
    var onInteract: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeUIView(context: Context) -> UIPageControl {
        let control = UIPageControl()
        control.backgroundStyle = .minimal
        control.hidesForSinglePage = true
        control.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        control.setContentHuggingPriority(.required, for: .horizontal)
        return control
    }

    func updateUIView(_ control: UIPageControl, context: Context) {
        context.coordinator.parent = self
        control.numberOfPages = count
        let current = min(max(page ?? 0, 0), max(count - 1, 0))
        if control.currentPage != current { control.currentPage = current }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIPageControl, context: Context) -> CGSize? {
        let size = uiView.size(forNumberOfPages: count)
        return CGSize(width: min(size.width, proposal.width ?? size.width), height: max(size.height, 26))
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject {
        var parent: PageControl
        init(parent: PageControl) { self.parent = parent }

        @objc func changed(_ control: UIPageControl) {
            let page = control.currentPage
            parent.onInteract()
            withAnimation(parent.reduceMotion ? nil : .smooth) { parent.page = page }
        }
    }
}
