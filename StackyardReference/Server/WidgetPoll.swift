import SwiftUI

extension EnvironmentValues {
    @Entry var serverClient: ServerClient?
}

extension View {
    /// Polls one widget's data from the server while Home is not behind Settings.
    /// Leaves `value` alone in the demo and when a request fails.
    func widgetPoll<T: Decodable & Sendable>(
        _ item: Item,
        endpoint: String?,
        query: [String: String] = [:],
        every interval: Duration,
        into value: Binding<T?>,
        failure: Binding<WidgetFailure?> = .constant(nil)
    ) -> some View {
        modifier(WidgetPoll(itemID: item.id, endpoint: endpoint, query: query, interval: interval, value: value, failure: failure))
    }

    func announcesFailure(_ failure: WidgetFailure?, loaded: Bool, name: String) -> some View {
        onChange(of: failure) { old, new in
            guard old == nil, let new, loaded else { return }
            let text = name.isEmpty ? new.line : String(localized: "\(name): \(new.line)")
            AccessibilityNotification.Announcement(text).post()
        }
    }
}

private struct WidgetPoll<T: Decodable & Sendable>: ViewModifier {
    let itemID: String
    let endpoint: String?
    let query: [String: String]
    let interval: Duration
    @Binding var value: T?
    @Binding var failure: WidgetFailure?
    @Environment(\.serverClient) private var client
    @Environment(\.homeActive) private var homeActive

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard value == nil, let data = client?.cache.widget(LaunchCache.key(itemID, endpoint, query)) else { return }
                value = try? JSONDecoder().decode(T.self, from: data)
            }
            .task(id: PollKey(server: client?.baseURL, active: homeActive)) {
                guard let client, homeActive else { return }
                while !Task.isCancelled {
                    do {
                        let data = try await client.widgetData(id: itemID, endpoint: endpoint, query: query)
                        value = try JSONDecoder().decode(T.self, from: data)
                        failure = nil
                    } catch let error as ServerError {
                        if !Task.isCancelled { failure = WidgetFailure(error) }
                    } catch is CancellationError {
                    } catch {
                        failure = WidgetFailure(kind: "upstream")
                    }
                    await PowerState.poll(interval)
                }
            }
    }
}

private struct PollKey: Equatable {
    let server: URL?
    let active: Bool
}
