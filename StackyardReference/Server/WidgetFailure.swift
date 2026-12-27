import SwiftUI

/// The web's shared widget failure line (widget-error.js): one glyph and one
/// short line per kind. A response's own error text is never shown.
nonisolated struct WidgetFailure: Equatable, Sendable {
    let glyph: String
    let line: String

    init(kind: String?, code: String? = nil) {
        switch code {
        case "network.self-signed", "network.self-signed-public", "network.tls-expired", "network.tls-untrusted":
            (glyph, line) = ("sy-err-blocked", String(localized: "Certificate problem"))
            return
        case "upstream.rate-limit", "blocked.rate-limit":
            (glyph, line) = ("sy-err-slow", String(localized: "Too many requests"))
            return
        case "auth.permission":
            (glyph, line) = ("sy-err-key", String(localized: "Missing permission"))
            return
        default: break
        }
        switch kind {
        case "network": (glyph, line) = ("sy-err-offline", String(localized: "Out of reach"))
        case "timeout": (glyph, line) = ("sy-err-slow", String(localized: "Took too long"))
        case "auth": (glyph, line) = ("sy-err-key", String(localized: "Key rejected"))
        case "blocked": (glyph, line) = ("sy-err-blocked", String(localized: "Request blocked"))
        case "invalid": (glyph, line) = ("sy-err-unset", String(localized: "Not set up yet"))
        case "upstream": (glyph, line) = ("sy-err-odd", String(localized: "Service error"))
        default: (glyph, line) = ("sy-err-odd", String(localized: "Something went wrong"))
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

/// The web's .wt-cap: a 12 pt glyph and an 11 pt medium line, cut after two lines.
struct WidgetFailureCaption: View {
    let glyph: String?
    let line: String
    var center = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    init(failure: WidgetFailure) {
        glyph = failure.glyph
        line = failure.line
    }

    init(glyph: String?, line: String, center: Bool = false) {
        self.glyph = glyph
        self.line = line
        self.center = center
    }

    var body: some View {
        HStack(spacing: 5) {
            if let glyph {
                Image(glyph)
                    .resizable()
                    .frame(width: 12, height: 12)
                    .opacity(0.85)
                    .accessibilityHidden(true)
            }
            Text(line)
                .font(.system(size: 11, weight: .medium))
                .lineSpacing(11 * 1.3 - 13.1)
                .lineLimit(2)
                .multilineTextAlignment(center ? .center : .leading)
        }
        .foregroundStyle(ink)
    }

    private var ink: Color {
        let dark = colorScheme == .dark
        if contrast == .increased { return dark ? .white : .black }
        return dark ? .white.opacity(0.62) : Color(red: 0x63 / 255, green: 0x63 / 255, blue: 0x66 / 255)
    }
}

extension View {
    func staleData(_ stale: Bool) -> some View {
        saturation(stale ? 0 : 1)
    }
}
