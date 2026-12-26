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
    @State private var keyStored: Bool?
    @State private var editingKey = false
    @State private var keyDraft = ""
    @State private var uploading = false
    @State private var problem: Notice?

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
                        if store.isServer {
                            Button {
                                keyDraft = ""
                                editingKey = true
                            } label: {
                                ValueRow("API Key", value: keyStored == true ? "Set" : "Not set")
                            }
                            .foregroundStyle(.primary)
                        } else {
                            FieldRow(title: "API Key", text: $unsplashKey, prompt: "Paste your Unsplash API key", secure: true)
                        }
                        FieldRow(title: "Collection ID", text: $store.config.settings.wallpaperCollection)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        HStack {
                            Text("Today's Photo")
                            Spacer()
                            ConfirmingButton(title: "Shuffle", doneTitle: "Shuffled") { shuffle() }
                                .buttonStyle(.borderless)
                                .disabled(store.isServer && keyStored != true)
                        }
                    case .url:
                        HStack {
                            ValueRow("Image", value: photoName ?? "No image")
                            Spacer(minLength: 8)
                            if uploading {
                                ProgressView()
                            } else {
                                PhotosPicker("Upload", selection: $photo, matching: .images)
                                    .buttonStyle(.borderless)
                            }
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
                guard let item else { return }
                if store.isServer {
                    upload(item)
                } else {
                    photoName = "Photo"
                }
            }
            .task(id: store.client.map(ObjectIdentifier.init)) {
                keyStored = store.isServer ? await store.unsplashKeyConfigured() : nil
            }
            .alert("Unsplash API Key", isPresented: $editingKey) {
                SecureField("Paste your Unsplash API key", text: $keyDraft)
                Button("Save") { saveKey(keyDraft) }
                if keyStored == true {
                    Button("Remove Key", role: .destructive) { saveKey("") }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(keyStored == true ? "A key is stored on the server. A new one replaces it." : "The key is stored on the server and never sent back.")
            }
            .alert(
                problem?.title ?? "",
                isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } },
                presenting: problem
            ) { _ in
                Button("OK") {}
            } message: { notice in
                Text(notice.message)
            }
        }
    }

    private func saveKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do throws(ServerError) {
                try await store.perform { client throws(ServerError) in try await client.setUnsplashKey(trimmed) }
                keyStored = !trimmed.isEmpty
            } catch {
                problem = .failed(title: "Key Not Saved", message: error.message)
            }
        }
    }

    private func shuffle() {
        guard store.isServer else { return }
        Task {
            do throws(ServerError) {
                try await store.perform { client throws(ServerError) in try await client.nextWallpaper() }
            } catch {
                problem = .failed(title: "No New Photo", message: error.message)
            }
        }
    }

    /// Sends the photo as the web page would. HEIC and other formats the
    /// server refuses are sent as JPEG.
    private func upload(_ item: PhotosPickerItem) {
        uploading = true
        Task {
            defer {
                uploading = false
                photo = nil
            }
            guard let original = try? await item.loadTransferable(type: Data.self),
                  let file = WallpaperFile(original)
            else {
                problem = .failed(title: "Photo Not Uploaded", message: "The photo couldn't be read.")
                return
            }
            do throws(ServerError) {
                var address = ""
                try await store.perform { client throws(ServerError) in
                    address = try await client.uploadWallpaper(file.data, filename: file.filename, mimeType: file.mimeType)
                }
                store.config.settings.wallpaperUrl = address
                photoName = file.filename
            } catch {
                problem = .failed(title: "Photo Not Uploaded", message: error.message)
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

/// An image in a format the server takes: JPEG, PNG, WebP, AVIF or GIF, at most 16 MB.
nonisolated struct WallpaperFile: Sendable {
    let data: Data
    let filename: String
    let mimeType: String

    private static let limit = 16 * 1024 * 1024

    init?(_ original: Data) {
        let bytes = [UInt8](original.prefix(12))
        func starts(_ signature: [UInt8]) -> Bool { bytes.starts(with: signature) }
        var kind: (String, String)?
        if starts([0x89, 0x50, 0x4E, 0x47]) { kind = ("png", "image/png") }
        else if starts([0xFF, 0xD8, 0xFF]) { kind = ("jpg", "image/jpeg") }
        else if starts([0x47, 0x49, 0x46, 0x38]) { kind = ("gif", "image/gif") }
        else if bytes.count >= 12, starts([0x52, 0x49, 0x46, 0x46]), Array(bytes[8..<12]) == [0x57, 0x45, 0x42, 0x50] { kind = ("webp", "image/webp") }
        else if bytes.count >= 12, Array(bytes[4..<8]) == Array("ftyp".utf8), Array(bytes[8..<12]) == Array("avif".utf8) { kind = ("avif", "image/avif") }
        if let kind, original.count <= Self.limit {
            data = original
            filename = "wallpaper.\(kind.0)"
            mimeType = kind.1
            return
        }
        guard let image = UIImage(data: original) else { return nil }
        var quality = 0.85
        var scaled = image
        let longest = max(image.size.width * image.scale, image.size.height * image.scale)
        if longest > 4096 {
            let factor = 4096 / longest
            let size = CGSize(width: image.size.width * image.scale * factor, height: image.size.height * image.scale * factor)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            scaled = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        }
        var jpeg = scaled.jpegData(compressionQuality: quality)
        while let current = jpeg, current.count > Self.limit, quality > 0.4 {
            quality -= 0.15
            jpeg = scaled.jpegData(compressionQuality: quality)
        }
        guard let jpeg, jpeg.count <= Self.limit else { return nil }
        data = jpeg
        filename = "wallpaper.jpg"
        mimeType = "image/jpeg"
    }
}
