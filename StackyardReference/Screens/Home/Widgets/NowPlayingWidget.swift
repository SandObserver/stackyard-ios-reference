import SwiftUI

struct NowPlayingWidget: View {
    let item: Item

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.serverClient) private var client
    @Environment(\.openURL) private var openURL
    @AppStorage(PrefKey.demoWidgetData) private var demoWidgetData = false

    @State private var index = 0
    @State private var previousIndex = 0
    @State private var labelDirection: Double = 1
    @State private var swapCount = 0
    @State private var packRadius: CGFloat = NowPlayingGeometry.packRadius(NowPlayingSession.demo[0].progress)
    @State private var strandRadius: CGFloat = NowPlayingGeometry.packRadius(NowPlayingSession.demo[0].progress)
    @State private var strandOpacity: Double = 1
    @State private var packCount = 0
    @State private var spinBase: Double = 0
    @State private var spinStart = Date()
    @State private var leaderShown = true

    @State private var live: NowPlayingFeed?
    @State private var failure: WidgetFailure?
    @State private var onScreen = true
    private typealias G = NowPlayingGeometry

    private var demo: Bool { live == nil && (client == nil || demoWidgetData) }
    private var pending: Bool { live == nil && !demo }
    private var shownFailure: WidgetFailure? { demo ? nil : failure }

    private var provider: String {
        if let p = live?.provider, !p.isEmpty { return p }
        return item.raw["widgetConfig"]?.objectValue?["provider"]?.stringValue ?? ""
    }

    private var sessions: [NowPlayingSession] {
        guard let live else {
            return demo ? NowPlayingSession.demo : [NowPlayingSession.loading(provider: self.provider)]
        }
        let provider = self.provider
        let mapped = live.sessions.map { NowPlayingSession($0, provider: provider) }
        return mapped.isEmpty ? [NowPlayingSession.idle(provider: provider)] : mapped
    }

    private var link: URL? {
        let href = item.raw["widgetConfig"]?.objectValue?["href"]?.stringValue ?? ""
        let target = [session.link, live?.link ?? "", href].first { !$0.isEmpty } ?? ""
        guard !target.isEmpty, ForeignImport.isSafeLinkUrl(target) else { return nil }
        return URL(string: target)
    }

    private var spokenLine: String {
        if pending { return shownFailure?.line ?? WidgetText.t("nowplaying", "widget.label") }
        let all = sessions
        guard all.count > 1 else { return session.spoken }
        let text = WidgetText.t("nowplaying", "ui.describeSessions", ["text": session.spoken, "count": all.count])
        return "\(text), \(position)"
    }

    private var position: String {
        String(localized: "\(WidgetText.number(index + 1)) of \(WidgetText.number(sessions.count))")
    }

    private func session(at i: Int) -> NowPlayingSession {
        let all = sessions
        return all[min(max(i, 0), all.count - 1)]
    }

    private var session: NowPlayingSession { session(at: index) }
    private var leader: Bool { pending || live?.sessions.isEmpty == true }
    private var targetRadius: CGFloat { leader ? G.leaderRadius : G.packRadius(session.progress) }
    private var spinning: Bool { session.playing && !reduceMotion && shownFailure == nil }

    var body: some View {
        ZStack(alignment: .topLeading) {
            linked(summary)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spokenLine)
                .accessibilityValue(pending ? "" : shownFailure?.line ?? "")
            band
        }
        .frame(width: 170, height: 170)
        .environment(\.colorScheme, .dark)
        .widgetPoll(item, endpoint: nil, every: .seconds(10), into: $live, failure: $failure)
        .announcesFailure(shownFailure, loaded: live != nil, name: item.label.isEmpty ? WidgetText.t("nowplaying", "widget.label") : item.label)
        .onScrollVisibilityChange(threshold: 0.05) { onScreen = $0 }
        .onAppear {
            packRadius = targetRadius
            strandRadius = targetRadius
            leaderShown = leader
        }
        .onChange(of: leader) { _, now in
            withAnimation(reduceMotion ? nil : .timingCurve(0.25, 0.1, 0.25, 1, duration: 0.2)) { leaderShown = now }
        }
        .onChange(of: targetRadius) { _, radius in movePack(to: radius) }
        .onChange(of: spinning) { wasSpinning, _ in
            let now = Date()
            spinBase = angle(at: now, spinning: wasSpinning).truncatingRemainder(dividingBy: 360)
            spinStart = now
        }
    }

    @ViewBuilder private func linked(_ content: some View) -> some View {
        if let link {
            Button { openURL(link) } label: { content.contentShape(.rect) }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isLink)
        } else {
            content
        }
    }

    private var summary: some View {
        ZStack(alignment: .topLeading) {
            window
            sticker
        }
        .frame(width: 170, height: 170)
    }

    private var window: some View {
        let shape = UnevenRoundedRectangle(
            cornerRadii: .init(topLeading: 5, bottomLeading: 38, bottomTrailing: 38, topTrailing: 5),
            style: .circular
        )
        return ZStack(alignment: .topLeading) {
            shape
                .fill(
                    EllipticalGradient(
                        stops: [
                            .init(color: G.hex(0x636366), location: 0),
                            .init(color: G.hex(0x48484A), location: 0.58),
                            .init(color: G.hex(0x48484A), location: 1),
                        ],
                        center: UnitPoint(x: 0.5, y: 0.2),
                        startRadiusFraction: 0,
                        endRadiusFraction: 1.35
                    )
                    .shadow(.inner(color: .black.opacity(0.5), radius: 2.5, x: 0, y: 2))
                )
                .overlay(shape.stroke(Color.black.opacity(0.28), lineWidth: 2).clipShape(shape))
                .nowPlayingPlace(x: G.margin, y: 99, width: G.inner, height: G.windowHeight)

            NowPlayingStrand(radius: strandRadius)
                .stroke(
                    leaderShown ? Color.white.opacity(0.45) : G.hex(0x0B0B0C),
                    style: StrokeStyle(lineWidth: leaderShown ? 0.9 : 1.3, lineCap: .round)
                )
                .opacity(strandOpacity)
                .frame(width: 170, height: 170)

            ZStack {
                NowPlayingTape()
                    .opacity(leaderShown ? 0 : 1)
                RadialGradient(
                    colors: [.white.opacity(0.06), .white.opacity(0.18)],
                    center: .center,
                    startRadius: 0,
                    endRadius: G.packMax * CGFloat(2).squareRoot()
                )
                .opacity(leaderShown ? 1 : 0)
            }
            .frame(width: 2 * G.packMax, height: 2 * G.packMax)
            .mask { Circle().frame(width: 2 * packRadius, height: 2 * packRadius) }
            .position(G.centre)

            Circle()
                .stroke(leaderShown ? Color.white.opacity(0.4) : Color.black.opacity(0.7), lineWidth: leader ? 0.75 : 0.5)
                .frame(width: 2 * packRadius - 0.5, height: 2 * packRadius - 0.5)
                .position(G.centre)

            TimelineView(.animation(minimumInterval: nil, paused: !spinning || !onScreen)) { context in
                NowPlayingReel(tint: G.tint(provider))
                    .frame(width: G.reelBox, height: G.reelBox)
                    .rotationEffect(.degrees(angle(at: context.date, spinning: spinning)))
            }
            .frame(width: G.reelBox, height: G.reelBox)
            .position(G.centre)

            VStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 1).fill(.white).frame(width: 12, height: 2)
                }
            }
            .opacity(0.5)
            .nowPlayingPlace(x: 79, y: 130, width: 12, height: 18)

            NowPlayingGlare()
                .fill(
                    LinearGradient(
                        colors: [.white.opacity(0.17), .white.opacity(0.04)],
                        startPoint: UnitPoint(x: 0.44, y: 0),
                        endPoint: UnitPoint(x: 0.82, y: 1)
                    )
                )
                .nowPlayingPlace(x: G.margin, y: 99, width: G.inner, height: G.windowHeight)
        }
        .frame(width: 170, height: 170)
        .clipShape(NowPlayingWindowClip())
    }

    private var sticker: some View {
        let shape = ContainerRelativeShape()
        return ZStack(alignment: .topLeading) {
            shape
                .fill(
                    LinearGradient(colors: [.white, G.hex(0xD2D2D2)], startPoint: .top, endPoint: .bottom)
                        .shadow(.inner(color: .white.opacity(0.6), radius: 0, x: 0, y: 1))
                )
                .overlay(shape.strokeBorder(Color.black.opacity(0.18), lineWidth: 1))
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill((shownFailure == nil ? G.tint(provider) : G.hex(0x636366)).shadow(.inner(color: .black.opacity(0.2), radius: 0, x: 0, y: 0.5)))
                        .frame(height: 19)
                }
                .clipShape(shape)
                .shadow(color: .black.opacity(0.35), radius: 1, x: 0, y: 1)
                .nowPlayingPlace(x: G.margin, y: G.margin, width: G.inner, height: 92 - G.margin)

            if let shownFailure {
                NowPlayingFailureLine(failure: shownFailure)
                    .frame(width: G.inner - 26, height: 46, alignment: .topLeading)
                    .nowPlayingPlace(x: G.margin + 13, y: G.margin + 9, width: G.inner - 26, height: 46)
            } else {
                swappingLabel { shown in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(shown.title)
                            .font(.system(size: 13, weight: shown.idle ? .semibold : .bold))
                            .foregroundStyle(G.hex(shown.idle ? 0x636366 : 0x1C1C1E))
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .autoDirection(shown.title)
                        Spacer(minLength: 0)
                        Text(shown.subtitle)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(G.hex(0x48484A))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .autoDirection(shown.subtitle)
                    }
                    .frame(width: G.inner - 26, height: 46, alignment: .topLeading)
                }
                .redacted(reason: pending ? .placeholder : [])
                .nowPlayingPlace(x: G.margin + 13, y: G.margin + 9, width: G.inner - 26, height: 46)
            }
        }
    }

    private var band: some View {
        HStack(spacing: 4) {
            swappingLabel { shown in
                Text(shown.player)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .autoDirection(shown.player)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityHidden(true)
            .allowsHitTesting(false)

            if sessions.count > 1 {
                pager
            }
        }
        .foregroundStyle(shownFailure == nil ? G.ink(provider) : .white)
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .nowPlayingPlace(x: G.margin, y: 73, width: G.inner, height: 19)
    }

    private var pager: some View {
        HStack(spacing: 0) {
            Button { go(-1) } label: {
                NowPlayingChevron(next: false).frame(width: 10, height: 10)
            }
            .buttonStyle(NowPlayingNavStyle(next: false))
            .accessibilityLabel(WidgetText.t("nowplaying", "ui.previous"))
            Text(localiseDigits("\(index + 1)/\(sessions.count)"))
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .frame(minWidth: 14)
                .accessibilityHidden(true)
            Button { go(1) } label: {
                NowPlayingChevron(next: true).frame(width: 10, height: 10)
            }
            .buttonStyle(NowPlayingNavStyle(next: true))
            .accessibilityLabel(WidgetText.t("nowplaying", "ui.next"))
        }
        .fixedSize()
    }

    private func swappingLabel<Content: View>(@ViewBuilder _ content: @escaping (NowPlayingSession) -> Content) -> some View {
        KeyframeAnimator(initialValue: NowPlayingLabelPhase(), trigger: swapCount) { phase in
            content(session(at: phase.swapped < 0.5 ? previousIndex : index))
                .opacity(phase.opacity)
                .offset(x: phase.offset)
        } keyframes: { _ in
            let d = reduceMotion ? 0 : labelDirection * (layoutDirection == .rightToLeft ? -1 : 1)
            KeyframeTrack(\.swapped) {
                MoveKeyframe(0)
                LinearKeyframe(0, duration: 0.16)
                MoveKeyframe(1)
            }
            KeyframeTrack(\.opacity) {
                MoveKeyframe(1)
                LinearKeyframe(0, duration: 0.16, timingCurve: G.exitCurve)
                LinearKeyframe(1, duration: 0.2, timingCurve: G.enterCurve)
            }
            KeyframeTrack(\.offset) {
                MoveKeyframe(0)
                LinearKeyframe(-6 * d, duration: 0.16, timingCurve: G.exitCurve)
                MoveKeyframe(6 * d)
                LinearKeyframe(0, duration: 0.2, timingCurve: G.enterCurve)
            }
        }
    }

    private func angle(at date: Date, spinning: Bool) -> Double {
        guard spinning else { return spinBase }
        let degreesPerSecond = 360 / G.hubTurnSeconds * Double(G.hubRadius / packRadius)
        return spinBase + date.timeIntervalSince(spinStart) * degreesPerSecond
    }

    private func go(_ step: Int) {
        guard sessions.count > 1 else { return }
        let now = Date()
        spinBase = angle(at: now, spinning: spinning).truncatingRemainder(dividingBy: 360)
        spinStart = now
        previousIndex = index
        index = (index + step + sessions.count) % sessions.count
        labelDirection = Double(step)
        swapCount += 1
        let said: String = "\(session.title), \(position)"
        AccessibilityNotification.Announcement(said).post()
    }

    private func movePack(to radius: CGFloat) {
        let now = Date()
        spinBase = angle(at: now, spinning: spinning).truncatingRemainder(dividingBy: 360)
        spinStart = now
        packCount += 1
        let mine = packCount
        guard !reduceMotion, abs(radius - packRadius) >= 1.5 else {
            packRadius = radius
            strandRadius = radius
            strandOpacity = 1
            return
        }
        withAnimation(.timingCurve(0.33, 1, 0.68, 1, duration: 0.45)) { packRadius = radius }
        withAnimation(.linear(duration: 0.09)) { strandOpacity = 0 }
        Task {
            try? await Task.sleep(for: .milliseconds(214))
            guard mine == packCount else { return }
            strandRadius = radius
            try? await Task.sleep(for: .milliseconds(124))
            guard mine == packCount else { return }
            withAnimation(.linear(duration: 0.11)) { strandOpacity = 1 }
        }
    }
}

nonisolated private struct NowPlayingFeed: Decodable, Sendable {
    struct Session: Decodable, Sendable {
        let title: String?
        let subtitle: String?
        let season: Int?
        let episode: Int?
        let progress: Double?
        let state: String?
        let player: String?
        let link: String?
    }
    var provider: String?
    var link: String?
    let sessions: [Session]
}

private struct NowPlayingSession {
    let title: String
    let subtitle: String
    let player: String
    let progress: Double
    let playing: Bool
    let spoken: String
    let link: String
    let idle: Bool

    init(title: String, subtitle: String, player: String, progress: Double, playing: Bool, spoken: String, link: String = "", idle: Bool = false) {
        self.idle = idle
        self.title = title
        self.subtitle = subtitle
        self.player = player
        self.progress = progress
        self.playing = playing
        self.spoken = spoken
        self.link = link
    }

    static let providerNames = ["plex": "Plex", "jellyfin": "Jellyfin", "emby": "Emby", "navidrome": "Navidrome"]

    /// Same text as the web widget's withCode, subline and describe.
    init(_ feed: NowPlayingFeed.Session, provider: String) {
        func t(_ key: String, _ vars: [String: Any] = [:]) -> String { WidgetText.t("nowplaying", key, vars) }
        var base = feed.subtitle ?? ""
        if let season = feed.season, let episode = feed.episode {
            let code = episodeCode(season, episode)
            base = base.isEmpty ? code : t("ui.seriesEpisode", ["series": base, "code": code])
        }
        let paused = feed.state == "paused"
        let title = feed.title ?? ""
        let player = feed.player ?? ""
        let providerName = Self.providerNames[provider]
        var spoken = t("ui.describeTitle", ["title": title])
        if !base.isEmpty { spoken = t("ui.describeSubtitle", ["text": spoken, "subtitle": base]) }
        if !player.isEmpty { spoken = t("ui.describePlayer", ["text": spoken, "player": player]) }
        if let providerName { spoken = t("ui.describeProvider", ["text": spoken, "provider": providerName]) }
        if paused { spoken = t("ui.describePaused", ["text": spoken]) }
        self.init(
            title: title,
            subtitle: paused ? (base.isEmpty ? t("ui.paused") : t("ui.pausedSubtitle", ["subtitle": "\u{2068}\(base)\u{2069}"])) : base,
            player: player.isEmpty ? providerName ?? "" : player,
            progress: feed.progress ?? 0,
            playing: !paused,
            spoken: spoken,
            link: feed.link ?? ""
        )
    }

    static func idle(provider: String) -> NowPlayingSession {
        let nothing = WidgetText.t("nowplaying", "ui.nothingPlaying")
        return NowPlayingSession(title: nothing, subtitle: "", player: providerNames[provider] ?? "", progress: 0, playing: false, spoken: nothing, idle: true)
    }

    static func loading(provider: String) -> NowPlayingSession {
        let label = WidgetText.t("nowplaying", "widget.label")
        return NowPlayingSession(title: label, subtitle: WidgetText.t("nowplaying", "ui.nothingPlaying"),
                                 player: providerNames[provider] ?? "", progress: 0, playing: false, spoken: label, idle: true)
    }

    static var demo: [NowPlayingSession] {
        [
            NowPlayingFeed.Session(title: "Interstellar", subtitle: "2014", season: nil, episode: nil, progress: 0.9, state: "playing", player: "Living Room TV", link: nil),
            NowPlayingFeed.Session(title: "Time", subtitle: "Hans Zimmer", season: nil, episode: nil, progress: 0.4, state: "paused", player: "Kitchen Speaker", link: nil),
        ].map { NowPlayingSession($0, provider: "jellyfin") }
    }
}

private struct NowPlayingLabelPhase {
    var offset: Double = 0
    var opacity: Double = 1
    var swapped: Double = 1
}

nonisolated private enum NowPlayingGeometry {
    static let margin: CGFloat = 16
    static let inner: CGFloat = 170 - 2 * margin
    static let windowHeight: CGFloat = 170 - margin - 99
    static let packMax: CGFloat = 55
    static let pxPerMM: CGFloat = packMax / 42
    static let centre = CGPoint(x: 85, y: 99)
    static let hubRadius: CGFloat = 13 * pxPerMM
    static let flangeRadius: CGFloat = min(45 * pxPerMM, packMax + 4)
    static let reelBox: CGFloat = flangeRadius * 2 + 2
    static let roller = CGPoint(x: 164, y: 153)
    static let rollerRadius: CGFloat = 3 * pxPerMM
    static let runTo = CGPoint(x: 167.9, y: 0)
    static let emptyRadius: CGFloat = hubRadius + 0.8 * pxPerMM
    static let leaderRadius: CGFloat = hubRadius + 0.5 * pxPerMM
    static let hubTurnSeconds: Double = 2 * Double.pi * 13 / 33.35

    static func tint(_ provider: String) -> Color {
        switch provider {
        case "plex": hex(0xE5A00D)
        case "jellyfin": hex(0x007CA6)
        case "emby": hex(0x4CAF50)
        case "navidrome": hex(0x0091FF)
        default: hex(0x8E8E93)
        }
    }

    /// White on Plex, Emby and Navidrome is below 4.5:1.
    static func ink(_ provider: String) -> Color {
        ["plex", "emby", "navidrome"].contains(provider) ? hex(0x1C1C1E) : .white
    }
    static let exitCurve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.23, y: 1), endControlPoint: UnitPoint(x: 0.32, y: 1))
    static let enterCurve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.32, y: 0.72), endControlPoint: UnitPoint(x: 0, y: 1))

    static func packRadius(_ progress: Double) -> CGFloat {
        let p = CGFloat(min(1, max(0, progress)))
        return (emptyRadius * emptyRadius + p * (packMax * packMax - emptyRadius * emptyRadius)).squareRoot()
    }

    static func hex(_ value: UInt32) -> Color {
        Color(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    static func sector(_ inner: CGFloat, _ outer: CGFloat, _ from: Double, _ to: Double) -> Path {
        var p = Path()
        p.addArc(center: .zero, radius: outer, startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false)
        p.addArc(center: .zero, radius: inner, startAngle: .degrees(to), endAngle: .degrees(from), clockwise: true)
        p.closeSubpath()
        return p
    }
}

/// The web's shared episode code, from the dashboard's widget strings.
nonisolated private func episodeCode(_ season: Int, _ episode: Int) -> String {
    let forms: [String: String] = [
        "en": "S{season}, E{episode}",
        "de": "S{season}, F{episode}",
        "es": "T{season}, E{episode}",
        "fr": "S{season}, \u{00C9}{episode}",
        "fa": "\u{0641}\u{0635}\u{0644} {season}\u{060C} \u{0642}\u{0633}\u{0645}\u{062A} {episode}",
        "zh-Hans": "\u{7B2C}{season}\u{5B63}\u{7B2C}{episode}\u{96C6}",
    ]
    return (forms[AppLanguage.code] ?? forms["en"]!)
        .replacingOccurrences(of: "{season}", with: localiseDigits(String(season)))
        .replacingOccurrences(of: "{episode}", with: localiseDigits(String(episode)))
}

/// The web's localiseDigits: each ASCII digit in the chosen language's digits, no separators.
nonisolated private func localiseDigits(_ text: String) -> String {
    text.map { c in c.isASCII && c.isNumber ? WidgetText.number(Int(String(c)) ?? 0) : String(c) }.joined()
}

private struct AutoDirection: ViewModifier {
    let text: String

    func body(content: Content) -> some View {
        if let rtl = firstStrongIsRightToLeft(text) {
            content.environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
        } else {
            content
        }
    }
}

nonisolated private func firstStrongIsRightToLeft(_ text: String) -> Bool? {
    for u in text.unicodeScalars {
        switch u.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter:
            switch u.value {
            case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF, 0x10800...0x10FFF, 0x1E800...0x1EFFF: return true
            default: return false
            }
        default: continue
        }
    }
    return nil
}

private extension View {
    /// The web's dir="auto": the first strong letter sets the text's direction.
    func autoDirection(_ text: String) -> some View {
        modifier(AutoDirection(text: text))
    }

    func nowPlayingPlace(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) -> some View {
        frame(width: width, height: height).position(x: x + width / 2, y: y + height / 2)
    }
}

private struct NowPlayingWindowClip: Shape {
    func path(in rect: CGRect) -> Path {
        UnevenRoundedRectangle(
            cornerRadii: .init(topLeading: 5, bottomLeading: 38, bottomTrailing: 38, topTrailing: 5),
            style: .circular
        )
        .path(in: CGRect(x: NowPlayingGeometry.margin, y: 99, width: NowPlayingGeometry.inner, height: NowPlayingGeometry.windowHeight))
    }
}

private struct NowPlayingStrand: Shape {
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        typealias G = NowPlayingGeometry
        let c = G.centre
        let dx = G.roller.x - c.x
        let dy = G.roller.y - c.y
        let length = hypot(dx, dy)
        let heading = atan2(dy, dx)
        let spread = acos(max(-1, min(1, (radius - G.rollerRadius) / length)))
        let a = sin(heading + spread) >= sin(heading - spread) ? heading + spread : heading - spread
        let n = CGPoint(x: cos(a), y: sin(a))
        var p = Path()
        p.move(to: CGPoint(x: c.x + radius * n.x, y: c.y + radius * n.y))
        p.addLine(to: CGPoint(x: G.roller.x + G.rollerRadius * n.x, y: G.roller.y + G.rollerRadius * n.y))
        p.addArc(center: G.roller, radius: G.rollerRadius, startAngle: .radians(Double(a)), endAngle: .zero, clockwise: n.y >= 0)
        p.addLine(to: G.runTo)
        return p
    }
}

private struct NowPlayingTape: View {
    var body: some View {
        Canvas { context, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let r = min(size.width, size.height) / 2
            context.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(NowPlayingGeometry.hex(0x25211F)))
            var grooves = Path()
            var g: CGFloat = 0.65
            while g < r {
                grooves.addEllipse(in: CGRect(x: c.x - g, y: c.y - g, width: 2 * g, height: 2 * g))
                g += 2.3
            }
            context.stroke(grooves, with: .color(NowPlayingGeometry.hex(0x1D1A19)), lineWidth: 1.3)
            let clear = Color.white.opacity(0)
            let sheen = Gradient(stops: [
                .init(color: clear, location: 0),
                .init(color: .white.opacity(0.10), location: 28.0 / 360),
                .init(color: clear, location: 64.0 / 360),
                .init(color: clear, location: 176.0 / 360),
                .init(color: .white.opacity(0.05), location: 208.0 / 360),
                .init(color: clear, location: 246.0 / 360),
                .init(color: clear, location: 1),
            ])
            context.fill(
                Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                with: .conicGradient(sheen, center: c, angle: .degrees(210))
            )
        }
    }
}

private struct NowPlayingReel: View {
    let tint: Color

    var body: some View {
        Canvas { context, size in
            typealias G = NowPlayingGeometry
            context.translateBy(x: size.width / 2, y: size.height / 2)
            let r = G.hubRadius
            let f = G.flangeRadius
            func disc(_ radius: CGFloat, _ x: CGFloat = 0, _ y: CGFloat = 0) -> Path {
                Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
            }

            var flange = disc(f)
            for k in 0..<3 {
                flange.addPath(G.sector(r * 1.18, r * 1.62, Double(k) * 120 - 116, Double(k) * 120 - 64))
            }
            for k in 0..<3 {
                flange.addPath(G.sector(f * 0.62, f * 0.8, Double(k) * 120 - 44, Double(k) * 120 - 16))
            }
            context.fill(flange, with: .color(.white.opacity(0.028)), style: FillStyle(eoFill: true))
            context.stroke(flange, with: .color(.white.opacity(0.15)), lineWidth: 0.7)

            context.fill(disc(r), with: .color(G.hex(0xECECF0)))
            context.stroke(disc(r), with: .color(.black.opacity(0.4)), lineWidth: 0.5)
            context.fill(disc(r * 0.7), with: .color(G.hex(0xE2E2E7)))
            context.stroke(disc(r * 0.7), with: .color(.black.opacity(0.18)), lineWidth: 0.5)

            let clip = G.sector(r * 0.66, r * 0.995, 64, 116)
            context.fill(clip, with: .color(tint))
            context.stroke(clip, with: .color(.black.opacity(0.45)), lineWidth: 0.5)

            for k in 0..<6 {
                let a = Double(k * 60 + 30) * .pi / 180
                let x = r * 0.46 * CGFloat(cos(a))
                let y = r * 0.46 * CGFloat(sin(a))
                let kr = r * 0.13
                context.fill(disc(kr, x, y), with: .color(G.hex(0xD9D9DE)))
                context.fill(disc(kr * 0.42, x - kr * 0.3, y - kr * 0.32), with: .color(.white.opacity(0.75)))
            }
            context.fill(disc(r * 0.16), with: .color(G.hex(0xD9D9DE)))
            context.fill(disc(r * 0.07, -r * 0.05, -r * 0.05), with: .color(.white.opacity(0.75)))
        }
    }
}

private struct NowPlayingChevron: Shape {
    let next: Bool

    func path(in rect: CGRect) -> Path {
        let back: [CGPoint] = [
            CGPoint(x: 15.4, y: 5.4), CGPoint(x: 9, y: 12), CGPoint(x: 15.4, y: 18.6),
            CGPoint(x: 13.8, y: 20.2), CGPoint(x: 5.8, y: 12), CGPoint(x: 13.8, y: 3.8),
        ]
        let s = min(rect.width, rect.height) / 24
        var p = Path()
        let points = back.map { pt in
            CGPoint(x: rect.minX + (next ? 24 - pt.x : pt.x) * s, y: rect.minY + pt.y * s)
        }
        p.addLines(points)
        p.closeSubpath()
        return p
    }
}

private struct NowPlayingNavStyle: ButtonStyle {
    let next: Bool
    @Environment(\.layoutDirection) private var layoutDirection

    func makeBody(configuration: Configuration) -> some View {
        let outwardLeft = next == (layoutDirection == .rightToLeft)
        let x: CGFloat = next ? (outwardLeft ? -20 : -9) : (outwardLeft ? -24 : -5)
        return configuration.label
            .flipsForRightToLeftLayoutDirection(true)
            .frame(width: 19, height: 19)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(red: 0.5, green: 0.5, blue: 0.5).opacity(configuration.isPressed ? 0.32 : 0))
            )
            .contentShape(.interaction, Path(CGRect(x: x, y: -14.5, width: 48, height: 48)))
    }
}

private struct NowPlayingGlare: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 142
        let sy = rect.height / 57
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy) }
        var p = Path()
        p.move(to: pt(62.575, 0.014))
        p.addCurve(to: pt(102.125, 0.009), control1: pt(75.760, -0.003), control2: pt(88.940, 0.005))
        p.addCurve(to: pt(116.069, 40.434), control1: pt(106.760, 13.488), control2: pt(111.454, 26.946))
        p.addCurve(to: pt(112.052, 48.865), control1: pt(117.243, 43.763), control2: pt(115.318, 47.721))
        p.addCurve(to: pt(89.413, 57.035), control1: pt(104.515, 51.611), control2: pt(96.958, 54.310))
        p.addCurve(to: pt(82.138, 55.163), control1: pt(86.907, 57.998), control2: pt(83.886, 57.229))
        p.addCurve(to: pt(79.503, 49.005), control1: pt(80.690, 53.415), control2: pt(80.329, 51.075))
        p.addCurve(to: pt(71.369, 49.030), control1: pt(76.793, 49.013), control2: pt(74.079, 48.984))
        p.addCurve(to: pt(71.573, 47.792), control1: pt(71.303, 48.582), control2: pt(70.979, 48.012))
        p.addCurve(to: pt(79.067, 47.733), control1: pt(74.063, 47.636), control2: pt(76.569, 47.788))
        p.addCurve(to: pt(75.859, 38.440), control1: pt(77.997, 44.637), control2: pt(76.922, 41.541))
        p.addCurve(to: pt(79.819, 38.377), control1: pt(77.179, 38.440), control2: pt(78.499, 38.419))
        p.addCurve(to: pt(79.810, 37.249), control1: pt(79.819, 38.094), control2: pt(79.814, 37.532))
        p.addCurve(to: pt(75.494, 37.156), control1: pt(78.370, 37.194), control2: pt(76.930, 37.169))
        p.addCurve(to: pt(75.660, 38.436), control1: pt(75.536, 37.477), control2: pt(75.619, 38.119))
        p.addCurve(to: pt(71.552, 38.394), control1: pt(74.291, 38.428), control2: pt(72.913, 38.529))
        p.addCurve(to: pt(71.382, 37.139), control1: pt(70.996, 38.145), control2: pt(71.294, 37.574))
        p.addCurve(to: pt(75.420, 37.173), control1: pt(72.726, 37.181), control2: pt(74.071, 37.177))
        p.addCurve(to: pt(62.575, 0.014), control1: pt(71.141, 24.788), control2: pt(66.862, 12.399))
        p.closeSubpath()
        return p
    }
}

private struct NowPlayingFailureLine: View {
    let failure: WidgetFailure

    var body: some View {
        HStack(alignment: .top, spacing: 5) {
            MotionGlyph(failure.glyph, size: 14)
                .padding(.top, 0.5)
            Text(failure.line)
                .font(.system(size: 12.5, weight: .semibold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
        .foregroundStyle(NowPlayingGeometry.hex(0x1C1C1E))
    }
}
