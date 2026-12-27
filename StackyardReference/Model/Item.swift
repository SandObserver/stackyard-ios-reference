import Foundation

nonisolated enum ItemKind: String, CaseIterable, Sendable {
    case app, widget, folder
}

nonisolated enum HealthCheckKind: String, CaseIterable, Identifiable, Sendable {
    case container, ping, proxmox
    var id: String { rawValue }
}

nonisolated enum WidgetSize: String, CaseIterable, Identifiable, Sendable {
    case small, medium, large, xlarge
    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: String(localized: "Small")
        case .medium: String(localized: "Medium")
        case .large: String(localized: "Large")
        case .xlarge: String(localized: "Extra Large")
        }
    }
}

/// One dashboard entry in Stackyard's config format. Keys this app does not
/// know are kept, so a save never drops data written by the server.
nonisolated struct Item: Codable, Hashable, Identifiable, Sendable {
    var raw: [String: JSONValue]

    init(raw: [String: JSONValue]) {
        self.raw = raw
    }

    init(from decoder: any Decoder) throws {
        raw = try decoder.singleValueContainer().decode([String: JSONValue].self)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(raw)
    }

    static func new(_ kind: ItemKind) -> Item {
        let id = "\(kind.rawValue)-\(UUID().uuidString.prefix(8).lowercased())"
        var raw: [String: JSONValue] = ["id": .string(id), "type": .string(kind.rawValue), "label": .string("")]
        if kind == .folder { raw["children"] = .array([]) }
        if kind == .widget {
            raw["widgetType"] = .string("clock")
            raw["widgetSize"] = .string(WidgetSize.medium.rawValue)
        }
        return Item(raw: raw)
    }

    var id: String { raw["id"]?.stringValue ?? "" }

    var kind: ItemKind { ItemKind(rawValue: raw["type"]?.stringValue ?? "") ?? .app }

    var label: String {
        get { raw["label"]?.stringValue ?? "" }
        set { raw["label"] = .string(newValue) }
    }

    var href: String? {
        get { raw["href"]?.stringValue }
        set { raw["href"] = newValue.flatMap { $0.isEmpty ? nil : .string($0) } }
    }

    var iconUrl: String? {
        get { raw["iconUrl"]?.stringValue }
        set { raw["iconUrl"] = newValue.flatMap { $0.isEmpty ? nil : .string($0) } }
    }

    /// A hex colour or a palette name. Nil and "auto" both mean the automatic tile.
    var color: String? {
        get { raw["color"]?.stringValue.flatMap { $0 == "auto" ? nil : $0 } }
        set { raw["color"] = .string(newValue ?? "auto") }
    }

    var skipTlsVerify: Bool {
        get { raw["skipTlsVerify"]?.boolValue == true }
        set { raw["skipTlsVerify"] = newValue ? .bool(true) : nil }
    }

    /// The Settings tile can be hidden from the home screen.
    var hidden: Bool {
        get { raw["hidden"]?.boolValue == true }
        set { raw["hidden"] = newValue ? .bool(true) : nil }
    }

    static let nameMax = 64
    static let urlMax = 2048
    static let fixedLabelMax = 10

    var isDocked: Bool {
        get { raw["dock"]?.boolValue == true }
        set { raw["dock"] = newValue ? .bool(true) : nil }
    }

    var isSystem: Bool { raw["system"] != nil }

    var children: [String] {
        get { raw["children"]?.arrayValue?.compactMap(\.stringValue) ?? [] }
        set { raw["children"] = .array(newValue.map(JSONValue.string)) }
    }

    var widgetType: String? {
        get { raw["widgetType"]?.stringValue }
        set { raw["widgetType"] = newValue.map(JSONValue.string) }
    }

    var widgetConfig: [String: JSONValue] {
        get { raw["widgetConfig"]?.objectValue ?? [:] }
        set { raw["widgetConfig"] = .object(newValue) }
    }

    var widgetSize: WidgetSize {
        get { WidgetSize(rawValue: raw["widgetSize"]?.stringValue ?? "") ?? .medium }
        set { raw["widgetSize"] = .string(newValue.rawValue) }
    }

    var healthCheckEnabled: Bool {
        get { raw[path: ["monitoring", "healthcheck", "enabled"]]?.boolValue == true }
        set { raw[path: ["monitoring", "healthcheck", "enabled"]] = newValue ? .bool(true) : nil }
    }

    var healthCheckKind: HealthCheckKind {
        get {
            if raw[path: ["monitoring", "healthcheck", "pingUrl"]] != nil { return .ping }
            if raw[path: ["monitoring", "healthcheck", "proxmoxGuest"]] != nil { return .proxmox }
            return .container
        }
        set {
            guard newValue != healthCheckKind else { return }
            for key in ["container", "pingUrl", "proxmoxGuest"] {
                raw[path: ["monitoring", "healthcheck", key]] = nil
            }
            raw[path: ["monitoring", "healthcheck", Self.targetKey(newValue)]] = .string("")
        }
    }

    /// The container name, ping URL or Proxmox guest for the current kind.
    var healthCheckTarget: String {
        get {
            let kind = healthCheckKind
            let legacy = kind == .container ? raw["container"]?.stringValue : nil
            return raw[path: ["monitoring", "healthcheck", Self.targetKey(kind)]]?.stringValue ?? legacy ?? ""
        }
        set {
            raw[path: ["monitoring", "healthcheck", Self.targetKey(healthCheckKind)]] = .string(newValue)
        }
    }

    var liveActivity: Bool {
        get { raw[path: ["monitoring", "activity", "enabled"]]?.boolValue == true }
        set { raw[path: ["monitoring", "activity", "enabled"]] = newValue ? .bool(true) : nil }
    }

    /// Proxmox guests are stored as numbers. Older configs hold strings.
    var proxmoxGuest: Int {
        get {
            let value = raw[path: ["monitoring", "healthcheck", "proxmoxGuest"]]
            return value?.doubleValue.map { Int($0) } ?? value?.stringValue.flatMap { Int($0) } ?? 0
        }
        set { raw[path: ["monitoring", "healthcheck", "proxmoxGuest"]] = newValue > 0 ? .number(Double(newValue)) : .string("") }
    }

    // MARK: Fixed Label

    var fixedLabelOn: Bool {
        get { raw[path: ["monitoring", "staticBadge", "enabled"]]?.boolValue == true }
        set { raw[path: ["monitoring", "staticBadge", "enabled"]] = .bool(newValue) }
    }

    var fixedLabelText: String {
        get { raw[path: ["monitoring", "staticBadge", "label"]]?.stringValue ?? "" }
        set { raw[path: ["monitoring", "staticBadge", "label"]] = .string(String(newValue.prefix(Self.fixedLabelMax))) }
    }

    var fixedLabelColor: String {
        get { raw[path: ["monitoring", "staticBadge", "color"]]?.stringValue ?? "info" }
        set { raw[path: ["monitoring", "staticBadge", "color"]] = .string(newValue) }
    }

    /// The web saves the block only with a label. Without one it drops it.
    mutating func tidyFixedLabel() {
        let text = fixedLabelText.trimmingCharacters(in: .whitespaces)
        if fixedLabelOn, !text.isEmpty {
            fixedLabelText = text
        } else {
            raw[path: ["monitoring", "staticBadge"]] = nil
        }
    }

    private static func targetKey(_ kind: HealthCheckKind) -> String {
        switch kind {
        case .container: "container"
        case .ping: "pingUrl"
        case .proxmox: "proxmoxGuest"
        }
    }
}
