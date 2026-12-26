import SwiftUI

/// The web's shared widget failure line (widget-error.js): one glyph and one
/// short line per kind. A response's own error text is never shown.
nonisolated struct WidgetFailure: Equatable, Sendable {
    let glyph: String
    let line: String

    init(kind: String?, code: String? = nil) {
        switch code {
        case "network.self-signed", "network.self-signed-public", "network.tls-expired", "network.tls-untrusted":
            (glyph, line) = ("sy-err-blocked", "Certificate problem")
            return
        case "upstream.rate-limit", "blocked.rate-limit":
            (glyph, line) = ("sy-err-slow", "Too many requests")
            return
        case "auth.permission":
            (glyph, line) = ("sy-err-key", "Missing permission")
            return
        default: break
        }
        switch kind {
        case "network": (glyph, line) = ("sy-err-offline", "Out of reach")
        case "timeout": (glyph, line) = ("sy-err-slow", "Took too long")
        case "auth": (glyph, line) = ("sy-err-key", "Key rejected")
        case "blocked": (glyph, line) = ("sy-err-blocked", "Request blocked")
        case "invalid": (glyph, line) = ("sy-err-unset", "Not set up yet")
        case "upstream": (glyph, line) = ("sy-err-odd", "Service error")
        default: (glyph, line) = ("sy-err-odd", "Something went wrong")
        }
    }

    init(_ error: ServerError) {
        switch error {
        case .server(let status, _):
            let kind = switch status {
            case 401, 403: "auth"
            case 503: "invalid"
            case 202, 504: "timeout"
            case 502: "network"
            case 400...: "upstream"
            default: "internal"
            }
            self.init(kind: kind)
        case .unreachable, .insecureConnection: self.init(kind: "network")
        case .signedOut, .incorrectPassword: self.init(kind: "auth")
        default: self.init(kind: "internal")
        }
    }
}

/// The web's .wt-cap: a 12 pt glyph and a bold 11 pt line.
struct WidgetFailureCaption: View {
    let failure: WidgetFailure
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 5) {
            Image(failure.glyph)
                .resizable()
                .frame(width: 12, height: 12)
                .opacity(0.85)
                .accessibilityHidden(true)
            Text(failure.line)
                .font(.system(size: 11, weight: .bold))
                .lineLimit(1)
        }
        .foregroundStyle(ink)
    }

    private var ink: Color {
        let dark = colorScheme == .dark
        if contrast == .increased { return dark ? .white : .black }
        return dark ? .white.opacity(0.62) : Color(red: 0x63 / 255, green: 0x63 / 255, blue: 0x66 / 255)
    }
}
