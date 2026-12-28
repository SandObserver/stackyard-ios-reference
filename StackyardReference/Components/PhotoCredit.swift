import SwiftUI

/// The Unsplash API terms require this credit wherever the photo shows.
struct ShortPhotoCredit: View {
    let credit: ServerClient.PhotoCredit

    private static let site = "Unsplash"

    var body: some View {
        HStack(spacing: 3) {
            Link(destination: credit.profile) {
                Text(credit.name).lineLimit(1).truncationMode(.tail)
            }
            .accessibilityLabel(String(localized: "Photo by \(credit.name) on \(Self.site)"))
            Text(verbatim: "·")
                .fixedSize()
                .accessibilityHidden(true)
            Link(destination: credit.site) {
                Text(verbatim: Self.site).fixedSize()
            }
        }
    }
}
