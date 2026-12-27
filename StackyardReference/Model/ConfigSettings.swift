import Foundation

nonisolated enum LabelsMode: String, CaseIterable, Identifiable, Sendable {
    case always, desktop, phone, never
    var id: String { rawValue }

    var title: String {
        switch self {
        case .always: String(localized: "Always")
        case .desktop: String(localized: "Desktop Only")
        case .phone: String(localized: "Phones Only")
        case .never: String(localized: "Never")
        }
    }
}

nonisolated enum LogLevel: String, CaseIterable, Identifiable, Sendable {
    case debug, info, warn, error
    var id: String { rawValue }

    var title: String {
        switch self {
        case .debug: String(localized: "Debug")
        case .info: String(localized: "Info")
        case .warn: String(localized: "Warnings")
        case .error: String(localized: "Errors")
        }
    }
}

nonisolated enum WallpaperSource: String, CaseIterable, Identifiable, Sendable {
    case unsplash, url, color
    var id: String { rawValue }

    var title: String {
        switch self {
        case .unsplash: "Unsplash"
        case .url: String(localized: "Image")
        case .color: String(localized: "Solid color")
        }
    }
}

nonisolated enum WallpaperFit: String, CaseIterable, Identifiable, Sendable {
    case fill, fit
    var id: String { rawValue }
    var title: String { self == .fill ? String(localized: "Fill") : String(localized: "Fit") }
}

/// The `settings` block of Stackyard's config. Keys this app does not know are
/// kept as they are.
nonisolated struct ConfigSettings: Codable, Hashable, Sendable {
    var raw: [String: JSONValue]

    init(raw: [String: JSONValue] = [:]) {
        self.raw = raw
    }

    init(from decoder: any Decoder) throws {
        raw = try decoder.singleValueContainer().decode([String: JSONValue].self)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(raw)
    }

    var language: String {
        get { raw["language"]?.stringValue ?? "en" }
        set { raw["language"] = .string(newValue) }
    }

    var logLevel: LogLevel {
        get { LogLevel(rawValue: raw["logLevel"]?.stringValue ?? "") ?? .info }
        set { raw["logLevel"] = .string(newValue.rawValue) }
    }

    var healthChecks: Bool {
        get { raw[path: ["server", "healthChecks"]]?.boolValue != false }
        set { raw[path: ["server", "healthChecks"]] = .bool(newValue) }
    }

    var showHealthyBadge: Bool {
        get { raw[path: ["server", "hideHealthyBadge"]]?.boolValue != true }
        set { raw[path: ["server", "hideHealthyBadge"]] = .bool(!newValue) }
    }

    var hostIp: String {
        get { raw[path: ["server", "hostIp"]]?.stringValue ?? "" }
        set { raw[path: ["server", "hostIp"]] = newValue.isEmpty ? nil : .string(newValue) }
    }

    var socketProxyUrl: String {
        get { raw[path: ["server", "socketProxyUrl"]]?.stringValue ?? "" }
        set { raw[path: ["server", "socketProxyUrl"]] = newValue.isEmpty ? nil : .string(newValue) }
    }

    var proxmoxUrl: String {
        get { raw[path: ["server", "proxmox", "url"]]?.stringValue ?? "" }
        set { raw[path: ["server", "proxmox", "url"]] = newValue.isEmpty ? nil : .string(newValue) }
    }

    var proxmoxTokenId: String {
        get { raw[path: ["server", "proxmox", "tokenId"]]?.stringValue ?? "" }
        set { raw[path: ["server", "proxmox", "tokenId"]] = newValue.isEmpty ? nil : .string(newValue) }
    }

    /// Written once to store a new secret. The server never sends it back.
    var proxmoxSecret: String {
        get { raw[path: ["server", "proxmox", "secret"]]?.stringValue ?? "" }
        set { raw[path: ["server", "proxmox", "secret"]] = newValue.isEmpty ? nil : .string(newValue) }
    }

    var proxmoxSecretSet: Bool { raw[path: ["server", "proxmox", "secretSet"]]?.boolValue == true }

    var proxmoxSelfSigned: Bool {
        get { raw[path: ["server", "proxmox", "skipTlsVerify"]]?.boolValue == true }
        set { raw[path: ["server", "proxmox", "skipTlsVerify"]] = newValue ? .bool(true) : nil }
    }

    var allowedHosts: [String] {
        get { raw[path: ["server", "allowedHosts"]]?.arrayValue?.compactMap(\.stringValue) ?? [] }
        set { raw[path: ["server", "allowedHosts"]] = newValue.isEmpty ? nil : .array(newValue.map(JSONValue.string)) }
    }

    var passwordProtection: Bool {
        get { raw[path: ["auth", "enabled"]]?.boolValue == true }
        set { raw[path: ["auth", "enabled"]] = .bool(newValue) }
    }

    /// Same mapping as Stackyard's `labelsMode` and `labelsFromMode`.
    var labelsMode: LabelsMode {
        get {
            let desktop = raw[path: ["showLabels", "desktop"]]?.boolValue != false
            let phone = raw[path: ["showLabels", "ios"]]?.boolValue == true
            if desktop { return phone ? .always : .desktop }
            return phone ? .phone : .never
        }
        set {
            raw["showLabels"] = .object([
                "desktop": .bool(newValue == .always || newValue == .desktop),
                "ios": .bool(newValue == .always || newValue == .phone),
            ])
        }
    }

    var keepAwake: Bool {
        get { raw["keepAwake"]?.boolValue == true }
        set { raw["keepAwake"] = .bool(newValue) }
    }

    var typeToSearch: Bool {
        get { raw["typeToSearch"]?.boolValue != false }
        set { raw["typeToSearch"] = .bool(newValue) }
    }

    var wallpaperSource: WallpaperSource {
        get { WallpaperSource(rawValue: raw[path: ["background", "type"]]?.stringValue ?? "") ?? .unsplash }
        set { raw[path: ["background", "type"]] = .string(newValue.rawValue) }
    }

    var wallpaperBrightness: Double {
        get { raw[path: ["background", "brightness"]]?.doubleValue ?? 0.62 }
        set { raw[path: ["background", "brightness"]] = .number(newValue) }
    }

    var wallpaperCollection: String {
        get { raw[path: ["background", "collection"]]?.stringValue ?? "" }
        set { raw[path: ["background", "collection"]] = .string(newValue) }
    }

    var wallpaperUrl: String {
        get { raw[path: ["background", "url"]]?.stringValue ?? "" }
        set { raw[path: ["background", "url"]] = .string(newValue) }
    }

    var wallpaperFit: WallpaperFit {
        get { raw[path: ["background", "fit"]]?.stringValue == "fit" ? .fit : .fill }
        set { raw[path: ["background", "fit"]] = .string(newValue.rawValue) }
    }

    var wallpaperColor: String {
        get { raw[path: ["background", "color"]]?.stringValue ?? "#0d1117" }
        set { raw[path: ["background", "color"]] = .string(newValue) }
    }
}
