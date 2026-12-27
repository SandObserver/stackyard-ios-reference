import SwiftUI

/// The web's books widget: one shelf, or three on large, of book spines in
/// the reader's own colours, with the book being read named below.
struct BooksWidget: View {
    let item: Item
    var preset: [String: JSONValue]? = nil

    @Environment(\.serverClient) private var client
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var data: BooksData?
    @State private var failure: WidgetFailure?
    @State private var pointed: Book.ID?
    @State private var settle: Task<Void, Never>?
    @AppStorage(PrefKey.demoWidgetData) private var demoWidgetData = false

    init(item: Item, preset: [String: JSONValue]? = nil) {
        self.item = item
        self.preset = preset
        _data = State(initialValue: preset.map(BooksData.init))
    }

    private var light: Bool { colorScheme == .light }
    private var shelfCount: Int { item.widgetSize == .large ? 3 : 1 }
    private var show: Int { item.widgetSize == .small ? 8 : 16 }
    private var href: String { item.raw["widgetConfig"]?.objectValue?["href"]?.stringValue ?? "" }

    private var grey: Color {
        if contrast == .increased { return light ? hex(0x3C3C43) : hex(0xEBEBF5) }
        return .accessibleSecondary
    }

    var body: some View {
        let design = HomeLayout.design(of: item.widgetSize)
        let demo = data == nil && (client == nil || demoWidgetData)
        card(data ?? (demo ? BooksData.demo : nil), failure: demo ? nil : failure, width: design.width, height: design.height)
            .frame(width: design.width, height: design.height)
            .onAppear { seed() }
            .task(id: "\(client?.baseURL.absoluteString ?? "")|\(demoWidgetData)") { await poll() }
            .announcesFailure(demo ? nil : failure, loaded: data != nil, name: item.label.isEmpty ? WidgetText.t("books", "widget.label") : item.label)
    }

    // MARK: Layout

    private func card(_ d: BooksData?, failure: WidgetFailure?, width: CGFloat, height: CGFloat) -> some View {
        let pending = d == nil
        let stale = failure != nil && !pending
        let rows = (0..<shelfCount).map { i in
            decorate(Array((d.map { i < $0.shelves.count ? $0.shelves[i].books : [] } ?? []).prefix(show)))
        }
        let all = rows.flatMap { $0 }
        let reading = all.first(where: \.inProgress)
        let resting = reading ?? all.first
        let empty = !pending && all.isEmpty
        let shelfLink = d.map { $0.link.isEmpty ? href : $0.link } ?? href
        let footBook = pointed.flatMap { id in all.first { $0.id == id } } ?? resting
        let headText = shelfCount > 1 || pending ? WidgetText.t("books", "widget.label") : shelfName(d?.shelves.first)
        let inner = width - 32
        let capRoom: CGFloat = failure == nil ? 0 : 14
        let room = height - 32 - 16 - (shelfCount > 1 ? 26 : 6) - 23 - capRoom
        let wrapHeight = shelfCount > 1 ? room / 3 : room

        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(headText)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(grey)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 16, maxHeight: 16, alignment: .leading)
                    .autoDirection(headText)
                    .redacted(reason: pending ? .placeholder : [])
                    .accessibilityAddTraits(shelfLink.isEmpty ? [] : .isLink)
                    .accessibilityAction { open(shelfLink) }
                if empty {
                    WidgetFailureCaption(glyph: nil, line: WidgetText.t("books", "ui.noBooks"), center: true)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    shelves(d, rows: rows, reading: reading, link: shelfLink, width: inner,
                            height: shelfCount > 1 ? wrapHeight - 17 : wrapHeight)
                        .padding(.top, shelfCount > 1 ? 10 : 6)
                }
            }
            .staleData(stale)
            .accessibilityHidden(pending)
            if let failure {
                WidgetFailureCaption(failure: failure)
                    .frame(maxWidth: .infinity, minHeight: 15 + capRoom, maxHeight: 15 + capRoom, alignment: .topLeading)
                    .padding(.top, 8)
            } else if pending {
                placeholderFoot
                    .padding(.top, 8)
            } else if !empty {
                foot(footBook)
                    .contentShape(Rectangle().inset(by: -5))
                    .onTapGesture { cycle(all, from: footBook) }
                    .padding(.top, 8)
            }
        }
        .padding(16)
        .frame(width: width, height: height, alignment: .topLeading)
        .contentShape(.rect)
        .onTapGesture { open(shelfLink) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(WidgetText.t("books", "widget.label"))
    }

    private func shelves(_ d: BooksData?, rows: [[Book]], reading: Book?, link: String, width: CGFloat, height: CGFloat) -> some View {
        VStack(spacing: 8) {
            ForEach(0..<shelfCount, id: \.self) { i in
                VStack(alignment: .leading, spacing: 4) {
                    if shelfCount > 1 {
                        let name = d.map { shelfName(i < $0.shelves.count ? $0.shelves[i] : nil) } ?? WidgetText.t("books", "ui.reading")
                        Text(name)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(grey)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: 13, maxHeight: 13, alignment: .leading)
                            .autoDirection(name)
                            .redacted(reason: d == nil ? .placeholder : [])
                    }
                    if d == nil {
                        placeholderShelf(width: width, height: height)
                    } else {
                        shelf(rows[i], reading: reading, link: link, width: width, height: height)
                    }
                }
            }
        }
    }

    private func placeholderShelf(width: CGFloat, height: CGFloat) -> some View {
        let n = min(show, max(5, Int((width / 18).rounded(.down))))
        return ZStack(alignment: .bottom) {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<n, id: \.self) { i in
                    UnevenRoundedRectangle(topLeadingRadius: 1.5, topTrailingRadius: 1.5)
                        .fill(Color(.quaternaryLabel))
                        .frame(width: CGFloat(14 + (i * 7) % 5), height: (height - 1) * CGFloat(62 + (i * 37) % 32) / 100)
                }
            }
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, 1)
            .clipped()
            shelfFloor(width: width)
        }
        .frame(width: width, height: height)
    }

    private var placeholderFoot: some View {
        HStack(spacing: 8) {
            Text(WidgetText.t("books", "ui.reading"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(.label))
            Spacer(minLength: 0)
            Text(WidgetText.t("books", "ui.unread"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(grey)
        }
        .lineLimit(1)
        .redacted(reason: .placeholder)
        .frame(height: 15)
        .accessibilityHidden(true)
    }

    private func shelfFloor(width: CGFloat) -> some View {
        let line = light ? Color.black.opacity(0.5) : hex(0xEBEBF5, 0.5)
        let shadowAlpha = light ? 0.175 : 0.5
        return ZStack(alignment: .bottom) {
            Rectangle().fill(line).frame(height: 1)
            Canvas { ctx, size in
                let rx = size.width / 2, ry = size.height
                ctx.scaleBy(x: rx / ry, y: 1)
                let c = CGPoint(x: size.width / 2 * ry / rx, y: size.height)
                ctx.fill(Path(CGRect(x: 0, y: 0, width: size.width * ry / rx, height: size.height)),
                         with: .radialGradient(Gradient(colors: [.black.opacity(shadowAlpha), .black.opacity(0)]),
                                               center: c, startRadius: 0, endRadius: ry))
            }
            .frame(width: width * 0.9, height: 10)
            .offset(y: 1)
            .allowsHitTesting(false)
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    private func shelf(_ books: [Book], reading: Book?, link: String, width: CGFloat, height: CGFloat) -> some View {
        let room = width - 4
        var shown: [Book] = []
        var used: CGFloat = 0
        for b in books {
            let w = b.width + (shown.isEmpty ? 0 : 2)
            if !shown.isEmpty && used + w > room { break }
            used += w
            shown.append(b)
        }
        let sparse = shown.count > 1 && used < room * 2 / 3
        let content = height - 1

        return ZStack(alignment: .bottom) {
            if books.isEmpty {
                Text(WidgetText.t("books", "ui.noBooks"))
                    .font(.system(size: 11))
                    .foregroundStyle(grey)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, b in
                        spine(b, height: content * b.heightPercent / 100,
                              current: b.id == reading?.id, lean: sparse && i == shown.count - 1, link: b.link.isEmpty ? link : b.link)
                    }
                }
                .padding(.leading, sparse ? 6 : 2)
                .padding(.trailing, 2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: sparse ? .bottomLeading : .bottom)
                .padding(.bottom, 1)
            }
            shelfFloor(width: width)
        }
        .frame(width: width, height: height)
    }

    /// The first tap lifts a book and names it below for 3 seconds; a second tap opens it.
    private func pick(_ b: Book, link: String) {
        if pointed == b.id {
            pointed = nil
            open(link)
            return
        }
        point(b.id)
    }

    private func cycle(_ books: [Book], from shown: Book?) {
        guard !books.isEmpty else { return }
        let at = shown.flatMap { b in books.firstIndex { $0.id == b.id } }
        let next = pointed == nil ? (at ?? 0) : ((at ?? -1) + 1) % books.count
        point(books[next].id)
    }

    private func point(_ id: Book.ID) {
        pointed = id
        settle?.cancel()
        settle = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { pointed = nil }
        }
    }

    private func spine(_ b: Book, height: CGFloat, current: Bool, lean: Bool, link: String) -> some View {
        let ink: Color = b.darkInk ? .black : .white
        let up = pointed == b.id
        let dim = pointed != nil && !up
        let top: CGFloat = current ? 15 : 7
        let maxLen = max(0, height - (current || b.finished ? 24 : 16))
        let rtl = layoutDirection == .rightToLeft
        return ZStack(alignment: .top) {
            Rectangle().fill(b.color)
            LinearGradient(colors: [.white.opacity(0.07), .black.opacity(0.07)], startPoint: .top, endPoint: .bottom)
            HStack(spacing: 0) {
                Rectangle().fill(.white.opacity(0.06)).frame(width: 1)
                Spacer(minLength: 0)
                Rectangle().fill(.black.opacity(0.14)).frame(width: 1)
            }
            Rectangle().fill(.white.opacity(0.24)).frame(height: 0.5)
            Rectangle().fill(ink.opacity(0.18)).frame(height: 1)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 5)
            if current {
                Path { p in
                    p.addLines([CGPoint(x: 0, y: 0), CGPoint(x: 4, y: 0), CGPoint(x: 4, y: 13), CGPoint(x: 2, y: 9.88), CGPoint(x: 0, y: 13)])
                    p.closeSubpath()
                }
                .fill(hex(0xD6453D))
                .frame(width: 4, height: 13)
                .offset(y: -1)
            }
            Text(b.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: maxLen, height: 11, alignment: rtl ? .trailing : .leading)
                .rotationEffect(.degrees(90))
                .frame(width: 11, height: maxLen)
                .padding(.top, top)
            if b.finished {
                Circle().fill(ink.opacity(0.55)).frame(width: 4, height: 4)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 9)
            }
        }
        .frame(width: b.width, height: height)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 1.5, topTrailingRadius: 1.5))
        .overlay { if dim { Color.black.opacity(0.18) } }
        .brightness(up ? 0.03 : 0)
        .offset(y: up && !reduceMotion ? -4 : 0)
        .animation(reduceMotion ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.2), value: up)
        .rotationEffect(.degrees(lean ? (rtl ? 8 : -8) : 0), anchor: UnitPoint(x: rtl ? 1 : 0, y: 1))
        .padding(.leading, lean ? 10 : 0)
        .contentShape(Rectangle().inset(by: up ? -max(0, (24 - b.width) / 2) : 0))
        .zIndex(up ? 1 : 0)
        .onTapGesture { pick(b, link: link) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(describe(b))
        .accessibilityAction { open(link) }
        .accessibilityAddTraits(link.isEmpty ? .isImage : .isLink)
    }

    private func foot(_ b: Book?) -> some View {
        let small = item.widgetSize == .small
        let progress = b.map(progressText)
        let title = b.map { $0.title.isEmpty ? WidgetText.t("books", "ui.untitled") : $0.title } ?? ""
        return HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(.label))
                .lineLimit(1)
                .autoDirection(title)
                .layoutPriority(1)
            if small {
                Spacer(minLength: 0)
            } else {
                Text(b?.author ?? "")
                    .font(.system(size: 12))
                    .foregroundStyle(grey)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .autoDirection(b?.author ?? "")
                if let b, b.inProgress {
                    Capsule().fill(Color(.systemFill))
                        .frame(width: 44, height: 3)
                        .overlay(alignment: .leading) {
                            Capsule().fill(Color.primary).frame(width: 44 * (b.progress! * 100).rounded() / 100)
                        }
                }
            }
            Text(progress?.text ?? "")
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(progress?.done == true ? Color.success : grey)
                .lineLimit(1)
                .fixedSize()
        }
        .frame(height: 15)
        .accessibilityHidden(true)
    }

    // MARK: Data

    private func shelfName(_ s: BooksData.Shelf?) -> String {
        if let name = s?.name, !name.isEmpty { return name }
        switch s?.source {
        case "recently": return WidgetText.t("books", "ui.srcRecently")
        case "unread": return WidgetText.t("books", "ui.srcUnread")
        default: return WidgetText.t("books", "ui.reading")
        }
    }

    private func progressText(_ b: Book) -> (text: String, done: Bool) {
        if b.finished { return (WidgetText.t("books", "ui.finished"), true) }
        if let p = b.progress { return (WidgetText.t("books", "ui.percentRead", ["pct": Int((p * 100).rounded())]), false) }
        return (WidgetText.t("books", "ui.unread"), false)
    }

    private func describe(_ b: Book) -> String {
        let title = b.title.isEmpty ? WidgetText.t("books", "ui.untitled") : b.title
        let p = progressText(b).text
        return b.author.isEmpty
            ? WidgetText.t("books", "ui.describe", ["title": title, "progress": p])
            : WidgetText.t("books", "ui.describeAuthor", ["title": title, "author": b.author, "progress": p])
    }

    private static let palette: [UInt32] = [0xE7E0D2, 0x3D5A80, 0xA8483E, 0xC9BBA0, 0x5C6B57, 0x8D99A6, 0x2E3340, 0xB58B52, 0x7B5E57, 0x4E6E6A]

    private func decorate(_ books: [BooksData.Raw]) -> [Book] {
        books.enumerated().map { i, b in
            var h: UInt32 = 2166136261
            for u in (b.title + "|\(i)").utf16 { h = (h ^ UInt32(u)) &* 16777619 }
            let len = Double(b.title.utf16.count)
            let width = CGFloat(max(14, min(19, 12 + Int((len * 0.35 + 0.5).rounded(.down)))) + Int(h % 2))
            let pct = shelfCount > 1 ? 90 + Double(h % 10) : 72 + Double(h % 24)
            let rgb = rgbOf(b.color) ?? {
                let v = Self.palette[Int((h >> 4) % 10)]
                return [Double((v >> 16) & 0xFF), Double((v >> 8) & 0xFF), Double(v & 0xFF)]
            }()
            return Book(id: "\(i)|\(b.title)|\(b.author)", title: b.title, author: b.author, progress: b.progress,
                        finished: b.finished, link: b.link, width: width, heightPercent: pct,
                        color: Color(.sRGB, red: rgb[0] / 255, green: rgb[1] / 255, blue: rgb[2] / 255),
                        darkInk: Self.prefersDarkInk(rgb))
        }
    }

    /// The web's toneForColor: black text when it out-contrasts white.
    private static func prefersDarkInk(_ c: [Double]) -> Bool {
        func lin(_ v: Double) -> Double { let x = v / 255; return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        let l = 0.2126 * lin(c[0]) + 0.7152 * lin(c[1]) + 0.0722 * lin(c[2])
        return (l + 0.05) / 0.05 > 1.05 / (l + 0.05)
    }

    private func open(_ link: String) {
        if !link.isEmpty, let url = URL(string: link) { openURL(url) }
    }

    private func seed() {
        guard preset == nil, data == nil, let raw = client?.cache.widget(LaunchCache.key(item.id, nil)), let value = try? JSONDecoder().decode(JSONValue.self, from: raw) else { return }
        if let o = value.objectValue { data = BooksData(o) }
    }

    private func poll() async {
        if preset != nil { return }
        guard let client else {
            data = nil
            failure = nil
            return
        }
        while !Task.isCancelled {
            do throws(ServerError) {
                let raw = try await client.widgetData(id: item.id, endpoint: nil)
                if let o = try? JSONDecoder().decode(JSONValue.self, from: raw).objectValue {
                    data = BooksData(o)
                    failure = nil
                }
            } catch {
                failure = WidgetFailure(error)
            }
            try? await Task.sleep(for: .seconds(300))
        }
    }
}

private extension View {
    /// The web's dir="auto": the first strong letter sets the text's direction.
    func autoDirection(_ text: String) -> some View {
        modifier(AutoDirection(text: text))
    }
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

private func firstStrongIsRightToLeft(_ text: String) -> Bool? {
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

private func hex(_ v: UInt32, _ a: Double = 1) -> Color {
    Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255, opacity: a)
}

private struct Book: Identifiable {
    let id: String
    let title: String
    let author: String
    let progress: Double?
    let finished: Bool
    let link: String
    let width: CGFloat
    let heightPercent: Double
    let color: Color
    let darkInk: Bool

    var inProgress: Bool { !finished && (progress ?? 0) > 0 && (progress ?? 1) < 1 }
}

nonisolated private struct BooksData {
    struct Raw {
        let title: String
        let author: String
        let progress: Double?
        let finished: Bool
        let color: String?
        let link: String
    }

    struct Shelf {
        let name: String
        let source: String
        let books: [Raw]
    }

    var shelves: [Shelf]
    var link: String

    init(_ o: [String: JSONValue]) {
        link = o["link"]?.stringValue ?? ""
        shelves = (o["shelves"]?.arrayValue ?? []).map { s in
            let s = s.objectValue ?? [:]
            return Shelf(name: s["name"]?.stringValue ?? "", source: s["source"]?.stringValue ?? "",
                         books: (s["books"]?.arrayValue ?? []).compactMap(\.objectValue).map { b in
                             Raw(title: b["title"]?.stringValue ?? "", author: b["author"]?.stringValue ?? "",
                                 progress: b["progress"]?.doubleValue, finished: b["finished"]?.boolValue ?? false,
                                 color: b["color"]?.stringValue, link: b["link"]?.stringValue ?? "")
                         })
        }
    }

    private init(shelves: [Shelf]) {
        self.shelves = shelves
        link = ""
    }

    static let titles: [(String, String)] = [
        ("The Left Hand of Darkness", "Ursula K. Le Guin"), ("Piranesi", "Susanna Clarke"), ("The Dispossessed", "Ursula K. Le Guin"),
        ("Klara and the Sun", "Kazuo Ishiguro"), ("A Memory Called Empire", "Arkady Martine"), ("The Vanished Birds", "Simon Jimenez"),
        ("Station Eleven", "Emily St. John Mandel"), ("The City and the City", "China Mieville"), ("Solaris", "Stanislaw Lem"),
        ("The Fifth Season", "N. K. Jemisin"), ("Never Let Me Go", "Kazuo Ishiguro"), ("Roadside Picnic", "Arkady and Boris Strugatsky"),
        ("Annihilation", "Jeff VanderMeer"), ("The Doors of Eden", "Adrian Tchaikovsky"), ("Exhalation", "Ted Chiang"),
        ("The Employees", "Olga Ravn"), ("Ancillary Justice", "Ann Leckie"), ("The Three-Body Problem", "Liu Cixin"),
        ("Hyperion", "Dan Simmons"), ("Blindsight", "Peter Watts"), ("The Sparrow", "Mary Doria Russell"),
        ("Void Star", "Zachary Mason"), ("Semiosis", "Sue Burke"), ("The Book of Strange New Things", "Michel Faber"),
        ("A Canticle for Leibowitz", "Walter M. Miller Jr."), ("Gnomon", "Nick Harkaway"), ("The Peripheral", "William Gibson"),
        ("Version Control", "Dexter Palmer"), ("Kindred", "Octavia E. Butler"), ("Parable of the Sower", "Octavia E. Butler"),
        ("Dawn", "Octavia E. Butler"), ("Childhood's End", "Arthur C. Clarke"), ("Rendezvous with Rama", "Arthur C. Clarke"),
        ("The Stars My Destination", "Alfred Bester"), ("Flowers for Algernon", "Daniel Keyes"),
        ("Do Androids Dream of Electric Sheep?", "Philip K. Dick"), ("Ubik", "Philip K. Dick"),
        ("The Man in the High Castle", "Philip K. Dick"), ("Neuromancer", "William Gibson"), ("Snow Crash", "Neal Stephenson"),
        ("Anathem", "Neal Stephenson"), ("The Quantum Thief", "Hannu Rajaniemi"), ("Embassytown", "China Mieville"),
        ("The Long Way to a Small Angry Planet", "Becky Chambers"), ("A Psalm for the Wild-Built", "Becky Chambers"),
        ("All Systems Red", "Martha Wells"), ("Children of Time", "Adrian Tchaikovsky"), ("Spin", "Robert Charles Wilson"),
    ]

    /// The web's demo: three disjoint runs of the same list.
    static let demo: BooksData = {
        func shelf(_ source: String, _ from: Int, _ to: Int) -> Shelf {
            Shelf(name: "", source: source, books: (from..<to).map { n in
                let finished = n % 5 == 2
                let unread = source == "unread" || n % 5 == 3
                return Raw(title: titles[n].0, author: titles[n].1,
                           progress: finished ? 1 : unread ? nil : ((0.05 + 0.9 * (0.5 + 0.5 * sin(1.7 * Double(n)))) * 1000).rounded() / 1000,
                           finished: finished, color: nil, link: "")
            })
        }
        return BooksData(shelves: [shelf("unread", 0, 16), shelf("recently", 16, 32), shelf("list", 32, 48)])
    }()
}
