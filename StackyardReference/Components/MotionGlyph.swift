import SwiftUI
import UIKit

/// A Stackyard icon that plays its symbol effect once when it appears.
/// It stays still with Reduce Motion on.
struct MotionGlyph: View {
    let name: String
    let size: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var trigger = 0
    @State private var lit = false

    init(_ name: String, size: CGFloat? = nil) {
        self.name = name
        self.size = size
    }

    var body: some View {
        glyph
            .task {
                guard !reduceMotion else { return }
                try? await Task.sleep(for: .milliseconds(250))
                trigger += 1
                guard name == "sy-err-offline" else { return }
                lit = true
                try? await Task.sleep(for: .seconds(1.4))
                lit = false
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder private var glyph: some View {
        switch name {
        case "sy-err-unset":
            Stacked(base: "sy-err-unset-track", size: size) {
                Image("sy-err-unset-knobs").symbolEffect(.wiggle.right.byLayer, value: trigger)
            }
        case "sy-err-odd", "sy-warning":
            Stacked(base: name + "-body", size: size) {
                Image(name + "-mark").symbolEffect(.bounce.down, value: trigger)
            }
        case "sy-err-offline":
            single.symbolEffect(.variableColor.iterative.dimInactiveLayers.nonReversing, options: .speed(0.8), isActive: lit)
        case "sy-err-slow":
            single.symbolEffect(.rotate.byLayer, options: .nonRepeating, value: trigger)
        case "sy-err-key":
            single.symbolEffect(.wiggle.left, options: .repeat(2), value: trigger)
        case "sy-search":
            single.symbolEffect(.wiggle, value: trigger)
        case "sy-dashboard":
            single.symbolEffect(.bounce.down, value: trigger)
        default:
            single.symbolEffect(.bounce, value: trigger)
        }
    }

    @ViewBuilder private var single: some View {
        if let size {
            Image(name).resizable().frame(width: size, height: size)
        } else {
            Image(name)
        }
    }
}

/// A moving piece drawn over the still rest of its icon.
private struct Stacked<Piece: View>: View {
    let base: String
    let size: CGFloat?
    @ViewBuilder let piece: Piece

    var body: some View {
        let stack = ZStack(alignment: Alignment(horizontal: .center, vertical: .firstTextBaseline)) {
            Image(base)
            piece
        }
        if let size {
            let natural = UIImage(named: base, in: nil, with: UIImage.SymbolConfiguration(pointSize: 100))?.size
                ?? CGSize(width: 100, height: 100)
            stack
                .font(.system(size: 100))
                .scaleEffect(x: size / natural.width, y: size / natural.height)
                .frame(width: size, height: size)
        } else {
            stack
        }
    }
}

/// The Stackyard logo with its arc turning, shown while the dashboard loads.
struct LoadingLogo: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: Alignment(horizontal: .center, vertical: .firstTextBaseline)) {
            arc
            Image("sy-logo-ink").foregroundStyle(Color.accessibleSecondary)
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private var arc: some View {
        let image = Image("sy-logo-arc").symbolRenderingMode(.monochrome).foregroundStyle(Color.accent)
        if reduceMotion {
            image.symbolEffect(.pulse, options: .repeat(.continuous))
        } else {
            image.symbolEffect(.rotate, options: .repeat(.continuous))
        }
    }
}

/// Wiggles the magnifier of the system search empty state once when it appears.
struct SearchWiggle: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var trigger = 0

    func body(content: Content) -> some View {
        content
            .symbolEffect(.wiggle, value: trigger)
            .task {
                guard !reduceMotion else { return }
                try? await Task.sleep(for: .milliseconds(250))
                trigger += 1
            }
    }
}
