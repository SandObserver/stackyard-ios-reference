import PhotosUI
import SwiftUI

struct DisplayScreen: View {
    @Environment(ConfigStore.self) private var store
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @AppStorage(PrefKey.displayMode) private var displayMode = DisplayMode.system
    @AppStorage(PrefKey.iconStyle) private var iconStyle = IconStyle.standard
    @AppStorage(PrefKey.glass) private var glass = 0.5
    @AppStorage(PrefKey.reduceTransparency) private var reduceTransparency = false
    @State private var unsplashKey = ""
    @State private var photo: PhotosPickerItem?
    @State private var photoName: String?

    var body: some View {
        @Bindable var store = store
        let settings = store.config.settings

        NavigationStack {
            Form {
                Section {
                    Picker("Display Mode", selection: $displayMode) {
                        ForEach(DisplayMode.allCases) { Text($0.title).tag($0) }
                    }
                    .tint(Color.accessibleSecondary)
                    Picker("Icons & Widgets", selection: $iconStyle) {
                        ForEach(IconStyle.allCases) { Text($0.title).tag($0) }
                    }
                    .tint(Color.accessibleSecondary)
                    Slider(value: $glass, in: 0...1) {
                        Text("Glass")
                    } minimumValueLabel: {
                        StackyardIcon("glass-clear").accessibilityHidden(true)
                    } maximumValueLabel: {
                        StackyardIcon("glass-tinted").accessibilityHidden(true)
                    }
                    .accessibilityValue(glassValue)
                } footer: {
                    Group {
                        Text("Saved on this device only.")
                    }
                    .foregroundStyle(Color.accessibleSecondary)
                }

                Section(titled: "Home Screen") {
                    Picker("Show App Names", selection: $store.config.settings.labelsMode) {
                        ForEach(LabelsMode.allCases) { Text($0.title).tag($0) }
                    }
                    .tint(Color.accessibleSecondary)
                    Toggle("Type to Search", isOn: $store.config.settings.typeToSearch)
                    .tint(Color.success)
                    Toggle("Keep Screen Awake", isOn: $store.config.settings.keepAwake)
                    .tint(Color.success)
                }

                Section(titled: "Wallpaper") {
                    Picker("Source", selection: $store.config.settings.wallpaperSource) {
                        ForEach(WallpaperSource.allCases) { Text($0.title).tag($0) }
                    }
                    .tint(Color.accessibleSecondary)
                    switch settings.wallpaperSource {
                    case .unsplash:
                        FieldRow(title: "API Key", text: $unsplashKey, prompt: "Paste your Unsplash API key", secure: true)
                            .disabled(store.isServer)
                        FieldRow(title: "Collection ID", text: $store.config.settings.wallpaperCollection)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        HStack {
                            Text("Today's Photo")
                            Spacer()
                            ConfirmingButton(title: "Shuffle", doneTitle: "Shuffled") {}
                                .buttonStyle(.borderless)
                                .disabled(store.isServer)
                        }
                    case .url:
                        HStack {
                            ValueRow("Image", value: photoName ?? "No image")
                            Spacer(minLength: 8)
                            PhotosPicker("Upload", selection: $photo, matching: .images)
                                .buttonStyle(.borderless)
                                .disabled(store.isServer)
                        }
                        FieldRow(title: "Image URL", text: $store.config.settings.wallpaperUrl)
                            .keyboardType(.URL)
                            .textContentType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Picker("Fit", selection: $store.config.settings.wallpaperFit) {
                            ForEach(WallpaperFit.allCases) { Text($0.title).tag($0) }
                        }
                        .tint(Color.accessibleSecondary)
                    case .color:
                        ColorPicker("Color", selection: wallpaperColor, supportsOpacity: false)
                    }
                    Slider(value: $store.config.settings.wallpaperBrightness, in: 0...1) {
                        Text("Brightness")
                    } minimumValueLabel: {
                        StackyardIcon("bright-lo").accessibilityHidden(true)
                    } maximumValueLabel: {
                        StackyardIcon("bright-hi").accessibilityHidden(true)
                    }
                    .accessibilityValue(Text(settings.wallpaperBrightness, format: .percent.precision(.fractionLength(0))))
                }

                Section {
                    Toggle("Reduce Transparency", isOn: systemReduceTransparency ? .constant(true) : $reduceTransparency)
                    .tint(Color.success)
                        .disabled(systemReduceTransparency)
                } header: {
                    Group {
                        Text("Accessibility")
                    }
                    .foregroundStyle(Color.accessibleSecondary)
                } footer: {
                    Text(systemReduceTransparency ? "On in iOS Settings." : "Saved on this device only.")
                        .foregroundStyle(Color.accessibleSecondary)
                }
            }
            .navigationTitle("Display")
            .settingsCloseButton()
            .onChange(of: photo) { _, item in
                photoName = item == nil ? nil : "Photo"
            }
        }
    }

    private var glassValue: String {
        switch glass {
        case ..<0.34: "Clear"
        case 0.67...: "Tinted"
        default: "Between Clear and Tinted"
        }
    }

    private var wallpaperColor: Binding<Color> {
        Binding {
            Color(hex: store.config.settings.wallpaperColor) ?? .black
        } set: {
            store.config.settings.wallpaperColor = $0.hexString
        }
    }
}
