import SwiftUI

// Where the settings are, and the search that leads to every single one. Part of AppParts: change it there, never inside an app.
//
//     let nav = PartNav(start: "general") {
//         PartEntry("General", page: "general", also: "start, basics, Allgemein")
//         PartEntry("Open at Login", page: "general", section: "Start", also: "autostart, boot, Autostart", spot: "login")
//     }
//     Toggle("Open at Login", isOn: $opens).partSpot("login")       // the row it leads to
//
// A page is named by a word, a page opened from it by both: "general" and "general/shortcuts".

/// One thing the search can lead to: a page, or a single setting on it.
struct PartEntry: Identifiable {
    let title: String, page: String
    var section: String?
    /// Other words for it in English and German, each a phrase of its own.
    var also: [String] = []
    /// The name its row has in `partSpot`. Nil for a whole page.
    var spot: String?
    /// The setting that has to be on before this one shows. Then the search leads there and says so.
    var needs: (title: String, spot: String)?
    /// For a row in a sheet: opens the sheet once the page is there.
    var sheet: (@MainActor () -> Void)?
    var id: String { page + "#" + (spot ?? "") + "#" + title }

    init(_ title: LocalizedStringResource, page: String, section: LocalizedStringResource? = nil, also: String = "", spot: String? = nil,
         needs: (title: LocalizedStringResource, spot: String)? = nil, sheet: (@MainActor () -> Void)? = nil) {
        self.title = title.text; self.page = page; self.section = section?.text
        self.also = also.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        self.spot = spot; self.needs = needs.map { ($0.title.text, $0.spot) }; self.sheet = sheet
    }
}

@resultBuilder
enum PartEntries {
    static func buildExpression(_ one: PartEntry) -> [PartEntry] { [one] }
    static func buildExpression(_ more: [PartEntry]) -> [PartEntry] { more }
    static func buildBlock(_ parts: [PartEntry]...) -> [PartEntry] { parts.flatMap { $0 } }
    static func buildOptional(_ part: [PartEntry]?) -> [PartEntry] { part ?? [] }
    static func buildEither(first: [PartEntry]) -> [PartEntry] { first }
    static func buildEither(second: [PartEntry]) -> [PartEntry] { second }
    static func buildArray(_ parts: [[PartEntry]]) -> [PartEntry] { parts.flatMap { $0 } }
}

@MainActor
final class PartNav: ObservableObject {
    /// Mac: the page chosen in the sidebar.
    @Published private(set) var tab: String
    /// The pages opened on top of it. iPhone: everything on top of the first screen.
    @Published var path: [String] = []
    @Published var text = "" { didSet { if text != oldValue { hits = PartHit.find(text, in: entries()); chosen = hits.first?.id } } }
    @Published private(set) var hits: [PartHit] = []
    @Published var chosen: String?
    /// The row that is lit up right now.
    @Published private(set) var lit: String?
    @Published private(set) var aim: Aim?
    /// Pages with a small dot in the Mac sidebar, such as "about" while an update is waiting. Rarely, and gone once it's dealt with.
    @Published var dots: Set<String> = []
    /// Counts up to put the keyboard into the search field.
    @Published private(set) var fieldCalls = 0

    struct Aim: Equatable { let page: String, spot: String, turn: Int }
    /// Everything the search can lead to right now, also for an app's test that opens every entry.
    var all: [PartEntry] { entries() }
    private let entries: () -> [PartEntry], defaults: UserDefaults, key: String
    /// Titles and symbols of the pages, for the list of results. `PartSettings` fills it in.
    var names: [String: PartTab] = [:]
    func tabOf(_ page: String) -> PartTab? { names[String(page.split(separator: "/").first ?? "")] }
    private var turn = 0, landed = 0, aimed = Date.distantPast, seen: Set<String> = [], shining: Task<Void, Never>?

    /// `entries` is asked anew for each search, because what there is can depend on the settings themselves.
    init(start: String, defaults: UserDefaults = .standard, key: String = "settingsPage", @PartEntries entries: @escaping () -> [PartEntry] = { [] }) {
        self.entries = entries; self.defaults = defaults; self.key = key
        tab = defaults.string(forKey: key) ?? start
    }

    var isSearching: Bool { !text.trimmingCharacters(in: .whitespaces).isEmpty }
    /// The page on top.
    var page: String { path.last ?? tab }

    func open(_ page: String) {
        let first = String(page.split(separator: "/").first ?? "")
        #if os(macOS)
        if tab != first { tab = first; defaults.set(first, forKey: key) }
        path = page == first ? [] : [page]
        #else
        path = page == first ? [first] : path.first == first || path.isEmpty && page != first ? path.filter { $0 != page } + [page] : [first, page]
        #endif
    }
    func back() { if !path.isEmpty { path.removeLast() } }
    func callField() { fieldCalls += 1 }

    /// A page that no longer exists, for example after an update, mustn't leave an empty window.
    func keep(to pages: [String]) { if !pages.contains(tab), let first = pages.first { tab = first; path = [] } }

    func move(_ step: Int) {
        guard !hits.isEmpty else { return }
        let at = hits.firstIndex { $0.id == chosen } ?? (step > 0 ? -1 : hits.count)
        chosen = hits[min(max(at + step, 0), hits.count - 1)].id
    }
    func openChosen() { if let hit = hits.first(where: { $0.id == chosen }) ?? hits.first { open(hit.entry) } }

    func open(_ entry: PartEntry) {
        chosen = entry.id
        open(entry.page)
        if entry.needs == nil, let sheet = entry.sheet { Task { try? await Task.sleep(for: .seconds(0.4)); sheet() } }
        guard let spot = entry.needs?.spot ?? entry.spot else { return }
        turn += 1; aimed = Date()
        aim = Aim(page: entry.page, spot: spot, turn: turn)
    }

    // MARK: Getting to the row

    /// Whether a row is there and fully in sight, for an app's test that opens every entry.
    func sees(_ spot: String) -> Bool {
        #if os(macOS)
        return seen.contains(spot) && spots[spot]?.view?.isInSight ?? true
        #else
        return seen.contains(spot)
        #endif
    }
    #if os(macOS)
    fileprivate var spots: [String: PartSpotView.Weak] = [:]
    #endif
    func saw(_ spot: String, _ visible: Bool) { if visible { seen.insert(spot) } else { seen.remove(spot) } }

    /// Every page that is alive gets the aim: the first screen, the one opened from it, a sheet. Only the one with the row on it lands.
    fileprivate func land(on proxy: ScrollViewProxy, rows: PartRows, isNew: Bool) async {
        guard let aim, aim.turn != landed, Date() < aimed + 4 else { return }
        // A page still on its way in: only once it stands.
        #if os(macOS)
        try? await Task.sleep(for: .seconds(isNew ? 0.12 : 0.03))
        #else
        try? await Task.sleep(for: .seconds(isNew ? 0.55 : 0.05))
        #endif
        // The row may come a moment later, for example once its page has loaded something.
        while rows.names[aim.spot] == nil {
            guard !Task.isCancelled, aim.turn != landed, Date() < aimed + 4 else { return }
            try? await Task.sleep(for: .seconds(0.05))
        }
        guard !Task.isCancelled, aim.turn != landed else { return }
        landed = aim.turn
        // In sight already, nothing moves.
        if !seen.contains(aim.spot) { withAnimation(isNew ? nil : .smooth(duration: 0.35)) { proxy.scrollTo(aim.spot, anchor: .center) } }
        shining?.cancel()
        shining = Task {
            withAnimation(.easeOut(duration: 0.25)) { lit = aim.spot }
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.8)) { lit = nil }
        }
        // Scrolling a page that has only just come in can fail. On the Mac, SwiftUI then even believes it is there, so the real scroll view is asked.
        for _ in 0..<3 {
            try? await Task.sleep(for: .seconds(isNew ? 0.2 : 0.5))
            if Task.isCancelled || sees(aim.spot) { return }
            #if os(macOS)
            spots[aim.spot]?.view?.bringIntoSight()
            #else
            proxy.scrollTo(aim.spot, anchor: .center)
            #endif
        }
    }
}

extension View {
    /// A row the search can lead to. Goes on the row itself, directly inside the card.
    func partSpot(_ name: String) -> some View { modifier(PartSpot(name: name)).id(name) }
    /// Built into `PartPage`. For a page or a sheet with a scroll view of its own. Rows of a lazy stack or a `List` only count once they are drawn.
    func partLands() -> some View { modifier(PartLands()) }
}

/// The rows on one page. A sheet with a `PartPage` has its own.
@MainActor
fileprivate final class PartRows: ObservableObject {
    let born = Date()
    /// Counted, because while a row is replaced the new one can come before the old one goes.
    private(set) var names: [String: Int] = [:]
    func add(_ name: String) { names[name, default: 0] += 1 }
    func remove(_ name: String) { let left = (names[name] ?? 1) - 1; names[name] = left > 0 ? left : nil }
}
private struct PartRowsKey: EnvironmentKey { static let defaultValue: PartRows? = nil }
private extension EnvironmentValues {
    var partRows: PartRows? { get { self[PartRowsKey.self] } set { self[PartRowsKey.self] = newValue } }
}

private struct PartSpot: ViewModifier {
    let name: String
    @Environment(\.partRows) private var rows
    @EnvironmentObject private var nav: PartNav
    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: PartStyle.radius - 5, style: .continuous).fill(.tint.opacity(0.24))
                    .padding(.horizontal, 6 - PartStyle.inset).padding(.vertical, -4)
                    .opacity(nav.lit == name ? 1 : 0).allowsHitTesting(false)
            }
            #if os(macOS)
            .background { PartSpotView(name: name, nav: nav) }
            #endif
            .onGeometryChange(for: Bool.self) { g in
                guard let window = g.bounds(of: .scrollView) else { return true }
                return window.minY + 40 <= 0 && g.size.height <= window.maxY
            } action: { nav.saw(name, $0) }
            .onAppear { rows?.add(name) }
            .onDisappear { rows?.remove(name); nav.saw(name, false) }
    }
}

#if os(macOS)
/// Knows where a row really is in the window's scroll view.
fileprivate struct PartSpotView: NSViewRepresentable {
    struct Weak { weak var view: Place? }
    final class Place: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        private var frames: (row: NSRect, window: NSRect, scroll: NSScrollView)? {
            guard let scroll = enclosingScrollView, let page = scroll.documentView else { return nil }
            let clip = scroll.contentView.bounds, edges = scroll.contentInsets
            return (convert(bounds, to: page), NSRect(x: clip.minX, y: clip.minY + edges.top, width: clip.width, height: clip.height - edges.top - edges.bottom), scroll)
        }
        var isInSight: Bool { frames.map { $0.row.minY >= $0.window.minY - 1 && $0.row.maxY <= $0.window.maxY + 1 } ?? true }
        func bringIntoSight() {
            guard let (row, window, scroll) = frames, let page = scroll.documentView else { return }
            let clip = scroll.contentView, edges = scroll.contentInsets
            let last = max(page.frame.height + edges.bottom - clip.bounds.height, -edges.top)
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: min(max(row.midY - window.height / 2 - edges.top, -edges.top), last)))
            scroll.reflectScrolledClipView(clip)
        }
    }
    let name: String, nav: PartNav
    func makeNSView(context: Context) -> Place { let view = Place(); nav.spots[name] = Weak(view: view); return view }
    func updateNSView(_ view: Place, context: Context) { if nav.spots[name]?.view !== view { nav.spots[name] = Weak(view: view) } }
}
#endif

private struct PartLands: ViewModifier {
    @EnvironmentObject private var nav: PartNav
    @StateObject private var rows = PartRows()
    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.environment(\.partRows, rows)
                .task(id: nav.aim) { await nav.land(on: proxy, rows: rows, isNew: Date().timeIntervalSince(rows.born) < 0.4) }
        }
    }
}

// MARK: - Finding

struct PartHit: Identifiable {
    let entry: PartEntry, score: Double
    /// The other word that was meant, if the title doesn't say why it's here.
    let because: String?
    var id: String { entry.id }

    static func find(_ text: String, in entries: [PartEntry]) -> [PartHit] {
        let asked = PartWords(text)
        guard !asked.all.isEmpty else { return [] }
        // "How do I turn off the …" is about the rest of it.
        let rest = asked.all.filter { !fillers.contains($0) }, words = rest.isEmpty ? asked.all : rest
        func all(typos: Bool) -> [PartHit] { entries.compactMap { hit($0, words, whole: asked.joined, typos: typos) } }
        // Only when nothing is spelled like that: what comes close.
        let exact = all(typos: false), found = exact.isEmpty ? all(typos: true) : exact
        // Equal ones in the order of the pages. What only just fits says little next to one that clearly does.
        let ranked = found.enumerated().sorted { $0.element.score != $1.element.score ? $0.element.score > $1.element.score : $0.offset < $1.offset }.map(\.element)
        guard let best = ranked.first?.score else { return [] }
        return Array(ranked.filter { $0.score > best * 0.34 }.prefix(24))
    }
    private static let fillers: Set<String> = [
        "a", "an", "the", "my", "i", "do", "to", "of", "for", "in", "on", "is", "how", "can", "turn", "set", "setting", "settings", "change", "enable", "disable", "off",
        "der", "die", "das", "ein", "eine", "den", "dem", "mein", "meine", "ich", "wie", "kann", "man", "zu", "von", "fur", "im", "am", "ist", "einstellung", "einstellungen", "andern", "einschalten", "ausschalten", "aktivieren", "deaktivieren",
    ]

    private static func hit(_ entry: PartEntry, _ words: [String], whole: String, typos: Bool) -> PartHit? {
        let title = PartWords(entry.title), also = entry.also.map { (text: $0, words: PartWords($0)) }, section = PartWords(entry.section ?? "")
        var score = 0.0, isDirect = false, inTitle = 0, reasons: [String: Double] = [:]
        for word in words {
            let a = title.match(word, typos: typos) * 10
            var b = 0.0, phrase: String?
            for one in also { let m = one.words.match(word, typos: typos) * 7.5; if m > b { b = m; phrase = one.text } }
            let best = max(a, b, section.match(word, typos: typos) * 4)
            guard best > 0 else { return nil }
            score += best
            if a > 0 || b > 0 { isDirect = true }
            if a > 0 { inTitle += 1 } else if b > 0, let phrase { reasons[phrase, default: 0] += b }
        }
        guard isDirect || words.allSatisfy({ section.match($0, typos: typos) > 0 }) else { return nil }
        score /= Double(words.count)
        if title.joined.hasPrefix(whole) { score += title.joined == whole ? 8 : 4 }
        if also.contains(where: { $0.words.joined == whole }) { score += 5 }
        if entry.spot == nil { score += 1.5 }
        return PartHit(entry: entry, score: score, because: inTitle == words.count ? nil : reasons.max { $0.value < $1.value }?.key)
    }
}

/// A text as its words, small and without accents.
struct PartWords {
    let all: [String]
    var joined: String { all.joined(separator: " ") }
    init(_ text: String) {
        all = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "’", with: "").replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "ß", with: "ss")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// How well a word being typed fits: 1 is the word itself.
    func match(_ word: String, typos: Bool) -> Double {
        var best = 0.0
        for (i, one) in all.enumerated() {
            if one == word { return 1 }
            if one.hasPrefix(word) { best = max(best, 0.7 + 0.25 * Double(word.count) / Double(one.count)) }
            // "wifi" for Wi-Fi, "fullscreen" for full screen.
            else if i + 1 < all.count, word.count > 3, (one + all[i + 1]).hasPrefix(word) { best = max(best, 0.85) }
            else if word.count >= 4, one.contains(word) { best = max(best, 0.5) }
            // "subtitle" and "subtitles".
            else if one.count >= 4, word.hasPrefix(one), word.count - one.count <= 3 { best = max(best, 0.7) }
            else if typos, word.count >= 4 {
                let part = Array(one.unicodeScalars.prefix(word.unicodeScalars.count + 1)), typed = Array(word.unicodeScalars)
                let off = min(Self.distance(typed, part), Self.distance(typed, Array(part.dropLast())))
                if off <= (word.count >= 8 ? 2 : 1) { best = max(best, 0.6 - 0.12 * Double(off)) }
            }
        }
        return best
    }
    /// Letters to change, add, leave out or swap.
    static func distance(_ a: [Unicode.Scalar], _ b: [Unicode.Scalar]) -> Int {
        guard !a.isEmpty, !b.isEmpty else { return max(a.count, b.count) }
        var rows = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { rows[i][0] = i }
        for j in 0...b.count { rows[0][j] = j }
        for i in 1...a.count { for j in 1...b.count {
            rows[i][j] = min(rows[i - 1][j] + 1, rows[i][j - 1] + 1, rows[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { rows[i][j] = min(rows[i][j], rows[i - 2][j - 2] + 1) }
        } }
        return rows[a.count][b.count]
    }
}
