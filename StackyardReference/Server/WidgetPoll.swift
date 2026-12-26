import SwiftUI

extension EnvironmentValues {
    @Entry var serverClient: ServerClient?
}

extension View {
    /// Polls one widget's data from the server while the view is on screen.
    /// Leaves `value` alone in the demo and when a request fails.
    func widgetPoll<T: Decodable & Sendable>(
        _ item: Item,
        endpoint: String?,
        query: [String: String] = [:],
        every interval: Duration,
        into value: Binding<T?>
    ) -> some View {
        modifier(WidgetPoll(itemID: item.id, endpoint: endpoint, query: query, interval: interval, value: value))
    }
}

private struct WidgetPoll<T: Decodable & Sendable>: ViewModifier {
    let itemID: String
    let endpoint: String?
    let query: [String: String]
    let interval: Duration
    @Binding var value: T?
    @Environment(\.serverClient) private var client

    func body(content: Content) -> some View {
        content.task(id: client?.baseURL) {
            guard let client else { return }
            while !Task.isCancelled {
                if let data = try? await client.widgetData(id: itemID, endpoint: endpoint, query: query),
                   let decoded = try? JSONDecoder().decode(T.self, from: data) {
                    value = decoded
                }
                try? await Task.sleep(for: interval)
            }
        }
    }
}
