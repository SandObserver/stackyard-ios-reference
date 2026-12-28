import PhotosUI
import SwiftUI

struct DisplayScreen: View {
    @Environment(ConfigStore.self) private var store
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @AppStorage(PrefKey.displayMode) private var displayMode = DisplayMode.system
    @AppStorage(PrefKey.iconStyle) private var iconStyle = IconStyle.standard
    @AppStorage(PrefKey.glass) private var glass = 0.0
    @AppStorage(PrefKey.reduceTransparency) private var reduceTransparency = false
    @State private var unsplashKey = ""
    @State private var photo: PhotosPickerItem?
    @State private var photoName: String?
    @State private var keyStored: Bool?
    @State private var editingKey = false
    @State private var keyDraft = ""
    @State private var uploading = false
    @State private var problem: Notice?
    @State private var urlDraft = ""
    @State private var shuffling = false
    @State private var shuffled = 0
    @State private var fetchingURL = false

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
                    StackedRow(title: Text("Glass")) {
                        TickSlider(value: snappedGlass, ticks: [0, 0.5, 1], minimumImage: "sy-glass-clear", maximumImage: "sy-glass-tinted",
                                   minimumEffect: .bounce.up.byLayer)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Glass")
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: glass = min(1, ((glass * 10).rounded() + 1) / 10)
                        case .decrement: glass = max(0, ((glass * 10).rounded() - 1) / 10)
                        @unknown default: break
                        }
                    }
                    .accessibilityValue(glassValue)
                    .sensoryFeedback(.selection, trigger: glass) { _, new in [0.0, 0.5, 1.0].contains(new) }
                    .disabled(reduceTransparency || systemReduceTransparency)
                } footer: {
                    Text(reduceTransparency || systemReduceTransparency
                         ? String(localized: "Saved on this device only. Glass is off while Reduce Transparency is on.")
                         : String(localized: "Saved on this device only.")).foregroundStyle(Color.accessibleSecondary)
                }

                Section {
                    Picker("Show App Names", selection: $store.config.settings.labelsMode) {
                        ForEach(LabelsMode.allCases) { Text($0.title).tag($0) }
                    }
                    .tint(Color.accessibleSecondary)
                    Toggle("Type to Search", isOn: $store.config.settings.typeToSearch)
                    Toggle("Keep Screen Awake", isOn: $store.config.settings.keepAwake)
                } header: {
                    Text("Home Screen")
                } footer: {
                    Text("Applies to every device. Keep Screen Awake needs HTTPS in a browser.").foregroundStyle(Color.accessibleSecondary)
                }

                Section {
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
                                ValueRow(String(localized: "API Key"), value: keyStored == true ? String(localized: "Set") : String(localized: "Not Set"))
                            }
                            .foregroundStyle(.primary)
                        } else {
                            FieldRow(title: String(localized: "API Key"), text: $unsplashKey, prompt: String(localized: "Paste your Unsplash API key"), secure: true)
                        }
                        FieldRow(title: String(localized: "Collection ID"), text: $store.config.settings.wallpaperCollection)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button {
                            shuffle()
                        } label: {
                            LabeledContent("Shuffle Today's Photo") {
                                if shuffling { ProgressView() }
                            }
                        }
                        .disabled(shuffling)
                        .sensoryFeedback(.success, trigger: shuffled)
                        PhotoCreditRow(shuffled: shuffled)
                            .disabled(store.isServer && keyStored != true)
                    case .url:
                        ValueRow(String(localized: "Image"), value: photoName ?? String(localized: "None"))
                        PhotosPicker(selection: $photo, matching: .images) { [uploading] in
                            LabeledContent("Choose Photo…") {
                                if uploading { ProgressView() }
                            }
                        }
                        .disabled(uploading)
                        LabeledContent("Image URL") {
                            HStack {
                                TextField("Image URL", text: $urlDraft, prompt: Text(verbatim: "https://"))
                                    .multilineTextAlignment(.trailing)
                                    .keyboardType(.URL)
                                    .textContentType(.URL)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .submitLabel(.done)
                                    .onSubmit { useLink(urlDraft) }
                                if fetchingURL { ProgressView() }
                            }
                        }
                        .onAppear { urlDraft = settings.wallpaperUrl }
                        .onChange(of: settings.wallpaperUrl) { _, new in urlDraft = new }
                        Picker("Fit", selection: $store.config.settings.wallpaperFit) {
                            ForEach(WallpaperFit.allCases) { Text($0.title).tag($0) }
                        }
                        .tint(Color.accessibleSecondary)
                    case .color:
                        WallpaperSwatches(selection: $store.config.settings.wallpaperColor)
                    }
                    if showsBrightness {
                        BrightnessRow(value: $store.config.settings.wallpaperBrightness)
                    }
                } header: {
                    Text("Wallpaper")
                } footer: {
                    switch settings.wallpaperSource {
                    case .unsplash: Text("Leave Collection ID blank for random. Shuffle picks a new photo on every screen.").foregroundStyle(Color.accessibleSecondary)
                    case .url: Text("A pasted link is copied to the server.").foregroundStyle(Color.accessibleSecondary)
                    case .color: EmptyView()
                    }
                }

                Section {
                    Toggle("Reduce Transparency", isOn: systemReduceTransparency ? .constant(true) : $reduceTransparency)
                        .disabled(systemReduceTransparency)
                } header: {
                    Text("Accessibility")
                } footer: {
                    Text(systemReduceTransparency ? String(localized: "On in iOS Settings.") : String(localized: "Saved on this device only.")).foregroundStyle(Color.accessibleSecondary)
                }
            }
            .navigationTitle("Display")
            .settingsCloseButton()
            .onChange(of: photo) { _, item in
                guard let item else { return }
                if store.isServer {
                    upload(item)
                } else {
                    photoName = String(localized: "Photo")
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
                Text(keyStored == true ? String(localized: "A key is stored on the server. A new one replaces it.") : String(localized: "The key is stored on the server and never sent back."))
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
                problem = .failed(title: String(localized: "Key Not Saved"), message: error.message)
            }
        }
    }

    private func shuffle() {
        guard store.isServer else { return }
        shuffling = true
        Task {
            defer { shuffling = false }
            do throws(ServerError) {
                try await store.perform { client throws(ServerError) in try await client.nextWallpaper() }
                shuffled += 1
            } catch {
                problem = .failed(title: String(localized: "No New Photo"), message: error.message)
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
                problem = .failed(title: String(localized: "Photo Not Uploaded"), message: String(localized: "The photo couldn't be read."))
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
                problem = .failed(title: String(localized: "Photo Not Uploaded"), message: error.message)
            }
        }
    }

    /// Snaps to Clear, the middle and Tinted when the thumb comes close, as the web slider does.
    /// Moves freely, and holds at Clear, the middle and Tinted when close to them.
    private var snappedGlass: Binding<Double> {
        Binding { glass } set: { value in
            glass = [0.0, 0.5, 1.0].first { abs(value - $0) < 0.04 } ?? value
        }
    }

    private var glassValue: String {
        switch glass {
        case 0: String(localized: "Clear")
        case 1: String(localized: "Tinted")
        default: glass.formatted(.percent.precision(.fractionLength(0)))
        }
    }

    /// Brightness has no effect on a colour or on the default wallpaper.
    private var showsBrightness: Bool {
        let s = store.config.settings
        switch s.wallpaperSource {
        case .color: return false
        case .url: return !s.wallpaperUrl.trimmingCharacters(in: .whitespaces).isEmpty
        case .unsplash: return !store.isServer || keyStored != false
        }
    }

    /// A link to another site is downloaded to the server, which then serves
    /// it. The web page's content policy refuses pictures from elsewhere.
    private func useLink(_ typed: String) {
        let link = typed.trimmingCharacters(in: .whitespaces)
        guard link != store.config.settings.wallpaperUrl else { return }
        guard store.isServer, link.wholeMatch(of: /[a-zA-Z][a-zA-Z\d+.\-]*:.*/) != nil else {
            store.config.settings.wallpaperUrl = link
            return
        }
        fetchingURL = true
        Task {
            defer { fetchingURL = false }
            do throws(ServerError) {
                var address = ""
                try await store.perform { client throws(ServerError) in address = try await client.fetchWallpaper(link) }
                store.config.settings.wallpaperUrl = address
                photoName = nil
            } catch {
                urlDraft = store.config.settings.wallpaperUrl
                problem = .failed(title: String(localized: "Wallpaper Not Saved"), message: error.message)
            }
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

private struct BrightnessRow: View {
    @Binding var value: Double

    var body: some View {
        StackedRow(title: Text("Brightness")) {
            TickSlider(value: $value, range: 0.1...1, minimumImage: "sy-bright-lo", maximumImage: "sy-bright-hi",
                       minimumEffect: .bounce.down, maximumEffect: .bounce.up.byLayer)
            .accessibilityLabel("Brightness")
            .accessibilityValue(Text(value, format: .percent.precision(.fractionLength(0))))
        }
    }
}

/// Today's Unsplash photo and the photographer credit Unsplash requires.
private struct PhotoCreditRow: View {
    let shuffled: Int
    @Environment(ConfigStore.self) private var store
    @State private var photo: ServerClient.TodaysPhoto?

    var body: some View {
        Group {
            if store.isServer, let credit = photo?.credit {
                HStack(spacing: 12) {
                    AsyncImage(url: thumbnail) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Color(uiColor: .tertiarySystemFill)
                    }
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
                    Text(attributed(credit))
                        .font(.subheadline)
                        .foregroundStyle(Color.accessibleSecondary)
                }
            }
        }
        .task(id: Key(pick: store.config.settings.raw["wallpaperPick"]?.stringValue, shuffled: shuffled)) {
            photo = await store.client?.todaysPhoto()
        }
    }

    private struct Key: Equatable {
        let pick: String?
        let shuffled: Int
    }

    private var thumbnail: URL? {
        guard let url = photo?.url, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        var items = (parts.queryItems ?? []).filter { !["w", "h", "fit", "crop"].contains($0.name) }
        items += [URLQueryItem(name: "w", value: "132"), URLQueryItem(name: "h", value: "132"), URLQueryItem(name: "fit", value: "crop")]
        parts.queryItems = items
        return parts.url
    }

    private func attributed(_ credit: ServerClient.PhotoCredit) -> AttributedString {
        let site = "Unsplash"
        var text = AttributedString(String(localized: "Photo by \(credit.name) on \(site)"))
        if let range = text.range(of: credit.name) {
            text[range].link = credit.profile
            text[range].foregroundColor = Color.accent
        }
        if let range = text.range(of: site, options: .backwards) {
            text[range].link = credit.site
            text[range].foregroundColor = Color.accent
        }
        return text
    }
}
