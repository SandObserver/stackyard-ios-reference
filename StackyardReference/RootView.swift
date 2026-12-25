import SwiftUI

struct RootView: View {
    var body: some View {
        TabView {
            Tab("Dashboard", systemImage: "square.grid.2x2") {
                PlaceholderScreen(title: "Dashboard")
            }
            Tab("Appearance", systemImage: "paintbrush") {
                AppearanceScreen()
            }
            Tab("General", systemImage: "gearshape") {
                PlaceholderScreen(title: "General")
            }
            Tab("About", systemImage: "info.circle") {
                PlaceholderScreen(title: "About")
            }
        }
    }
}

struct AppearanceScreen: View {
    @AppStorage("stackyardAccent") private var stackyardAccent = false
    @State private var brightness = 0.6

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Stackyard accent", isOn: $stackyardAccent)
                }
                Section("Brightness") {
                    Slider(value: $brightness) {
                        Text("Brightness")
                    } minimumValueLabel: {
                        Image(systemName: "sun.min")
                    } maximumValueLabel: {
                        Image(systemName: "sun.max")
                    }
                }
            }
            .navigationTitle("Appearance")
        }
    }
}

struct PlaceholderScreen: View {
    let title: String

    var body: some View {
        NavigationStack {
            ContentUnavailableView(title, systemImage: "hammer")
                .navigationTitle(title)
        }
    }
}
