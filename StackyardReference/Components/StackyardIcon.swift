import SwiftUI

/// An icon from the Stackyard icon set. It scales with Dynamic Type.
struct StackyardIcon: View {
    let name: String
    let size: CGFloat
    @ScaledMetric private var scale: CGFloat = 1

    init(_ name: String, size: CGFloat = 20) {
        self.name = name
        self.size = size
    }

    var body: some View {
        Image("sy-\(name)")
            .resizable()
            .scaledToFit()
            .frame(width: size * scale, height: size * scale)
            .accessibilityHidden(true)
    }
}

/// Section header text in the accessible secondary colour.
struct SectionTitle: View {
    let title: LocalizedStringKey

    var body: some View {
        Text(title).foregroundStyle(Color.accessibleSecondary)
    }
}

extension Section where Parent == SectionTitle, Footer == EmptyView, Content: View {
    init(titled title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.init(content: content, header: { SectionTitle(title: title) })
    }
}
