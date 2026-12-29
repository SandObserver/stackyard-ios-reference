import CoreSpotlight
import UIKit
import UniformTypeIdentifiers

/// Keep the index on this iPhone. Clear it on sign-out: it names the user's services.
enum SpotlightIndex {
    struct Entry: Equatable {
        let id: String
        let name: String
        let href: String
        let host: String?
        let icon: String?
    }

    static func entries(_ items: [Item]) -> [Entry] {
        items.compactMap { item in
            guard item.kind == .app, !item.isSystem, !item.hidden, let href = item.href, !href.isEmpty else { return nil }
            return Entry(id: item.id, name: item.spokenName, href: href, host: URL(string: href)?.host(), icon: item.iconUrl)
        }
    }

    static func update(_ entries: [Entry], icons: IconLoader?) async {
        var searchable: [CSSearchableItem] = []
        for entry in entries {
            let attributes = CSSearchableItemAttributeSet(contentType: .content)
            attributes.title = entry.name
            attributes.displayName = entry.name
            attributes.contentDescription = entry.host
            if let raw = entry.icon, let image = await icons?.image(for: raw) {
                attributes.thumbnailData = await ImageDecoding.png(image)
            }
            searchable.append(CSSearchableItem(uniqueIdentifier: entry.id, domainIdentifier: "apps", attributeSet: attributes))
        }
        let index = CSSearchableIndex.default()
        try? await index.deleteSearchableItems(withDomainIdentifiers: ["apps"])
        if !searchable.isEmpty { try? await index.indexSearchableItems(searchable) }
    }

    static func clear() {
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: ["apps"]) { _ in }
    }
}
