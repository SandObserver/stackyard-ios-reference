import SwiftUI

/// The current wallpaper, small, for the wallpaper Source row.
struct WallpaperChip: View {
    var body: some View {
        HomeWallpaper(size: CGSize(width: 64, height: 44))
            .frame(width: 64, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.separator, lineWidth: 0.5) }
            .accessibilityHidden(true)
    }
}
