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
    /// For a row in a sheet, or behind a switch on its page: opens it, in the same moment as the page.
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
    /// The row that is lit up right now. Kept apart, so that lighting one up redraws that row and not all of the settings.
    var lit: String? { glow.lit }
    fileprivate let glow = PartGlow()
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
    private var turn = 0, landed = 0, aimed = Date.distantPast, shining: Task<Void, Never>?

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
        // Already open: back to it, instead of the same page once more on top.
        if let at = path.firstIndex(of: page) { if at < path.count - 1 { path = Array(path.prefix(at + 1)) }; return }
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
        // At once: the system brings the sheet in as soon as its page is there.
        if entry.needs == nil { entry.sheet?() }
        guard let spot = entry.needs?.spot ?? entry.spot else { return }
        turn += 1; aimed = Date()
        aim = Aim(page: entry.page, spot: spot, turn: turn)
    }

    // MARK: Getting to the row

    /// Whether a row is there and fully in sight, for an app's test that opens every entry.
    func sees(_ spot: String) -> Bool { places[spot]?.view?.isInSight ?? false }
    fileprivate var places: [String: PartPlace.Weak] = [:]

    /// Every page that is alive gets the aim: the first screen, the one opened from it, a sheet. Only the one with the row on it lands.
    ///
    /// A page that is still coming in is at the right place before anyone sees it, so nothing scrolls. One that already stands scrolls there softly.
    /// Either way the row lights up only once everything is still.
    fileprivate func land(_ rows: PartRows) async {
        let isNew = rows.isNew
        defer { rows.isNew = false }
        guard let aim, aim.turn != landed, Date() < aimed + 4 else { return }
        // The row may come a moment later, for example once its page has loaded something.
        // Counted in steps and not by the clock: while a slow device is still building the page, none go by.
        var steps = 0
        while rows.places[aim.spot]?.view?.isReady != true {
            try? await Task.sleep(for: Self.step)
            steps += 1
            if steps > 15 { rows.isNew = false }
            guard !Task.isCancelled, aim.turn != landed, Date() < aimed + 4 else { return }
        }
        guard let place = rows.places[aim.spot]?.view else { return }
        landed = aim.turn
        shining?.cancel(); glow.lit = nil
        let arrives = isNew && rows.isNew, moves = !place.isInSight(margin: 8)
        if moves { rows.isMoved = arrives; place.bringIntoSight(softly: !arrives) }
        // Until then `arrange` keeps it there.
        for _ in 0..<(arrives ? Self.arrival : moves ? 20 : 0) { try? await Task.sleep(for: Self.step) }
        rows.isNew = false
        guard !Task.isCancelled else { return }
        shining = Task {
            glow.lit = aim.spot
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            glow.lit = nil
        }
        // Something above it that loaded late can push it out again.
        for _ in 0..<3 {
            try? await Task.sleep(for: .seconds(0.5))
            if Task.isCancelled || place.isHeld || place.isInSight { return }
            place.bringIntoSight(softly: true)
        }
    }
    /// While a new page comes in, from before its first picture: whatever else moves it on the way, it stays where the row is.
    fileprivate func arrange(_ place: PartPlace, _ name: String, _ rows: PartRows) {
        guard rows.isNew else { place.unfollow(); return }
        guard let aim, aim.spot == name, Date() < aimed + 4, place.isReady, !place.isHeld, rows.isMoved || !place.isInSight(margin: 8) else { return }
        rows.isMoved = true
        place.bringIntoSight(softly: false)
    }
    /// How long a page takes to come in.
    #if os(macOS)
    private static let arrival = 6
    #else
    private static let arrival = 28
    #endif
    private static let step = Duration.seconds(0.016)
}

@MainActor
fileprivate final class PartGlow: ObservableObject { @Published var lit: String? }

extension View {
    /// A row the search can lead to. Goes on the row itself, directly inside the card.
    func partSpot(_ name: String) -> some View { modifier(PartSpot(name: name)).id(name) }
    /// Built into `PartPage`. For a page or a sheet with a scroll view of its own. Rows of a lazy stack or a `List` only count once they are drawn.
    func partLands() -> some View { modifier(PartLands()) }
}

/// The rows on one page. A sheet with a `PartPage` has its own.
@MainActor
fileprivate final class PartRows: ObservableObject {
    weak var nav: PartNav?
    /// Until it has come in.
    var isNew = true
    /// It came in further down than its top.
    var isMoved = false
    private(set) var places: [String: PartPlace.Weak] = [:]
    func add(_ view: PartPlace, _ name: String) {
        guard places[name]?.view !== view else { return }
        places[name] = .init(view: view); nav?.places[name] = .init(view: view)
        view.rows = self
        view.laidOut = { [weak self, weak view] in if let self, let view { nav?.arrange(view, name, self) } }
    }
}
private struct PartRowsKey: EnvironmentKey { static let defaultValue: PartRows? = nil }
private extension EnvironmentValues {
    var partRows: PartRows? { get { self[PartRowsKey.self] } set { self[PartRowsKey.self] = newValue } }
}

private struct PartLands: ViewModifier {
    @EnvironmentObject private var nav: PartNav
    @StateObject private var rows = PartRows()
    func body(content: Content) -> some View {
        rows.nav = nav
        return content.environment(\.partRows, rows).task(id: nav.aim) { await nav.land(rows) }
    }
}

private struct PartSpot: ViewModifier {
    let name: String
    @Environment(\.partRows) private var rows
    func body(content: Content) -> some View {
        content.background { if let rows, let glow = rows.nav?.glow { PartLight(glow: glow, name: name); PartPlaceView(name: name, rows: rows) } }
    }
}
private struct PartLight: View {
    @ObservedObject var glow: PartGlow
    let name: String
    var body: some View {
        let isLit = glow.lit == name
        RoundedRectangle(cornerRadius: PartStyle.radius - 5, style: .continuous).fill(.tint.opacity(0.24))
            .padding(.horizontal, 6 - PartStyle.inset).padding(.vertical, -4)
            .opacity(isLit ? 1 : 0).animation(isLit ? .easeInOut(duration: 0.35) : .easeInOut(duration: 0.8), value: isLit).allowsHitTesting(false)
    }
}

// MARK: Where a row really is

// Asked from the real scroll view: SwiftUI's own way there can fail on a page that has only just come in, and then even believes it has arrived.

#if os(macOS)
fileprivate final class PartPlace: NSView {
    struct Weak { weak var view: PartPlace? }
    weak var rows: PartRows?
    var laidOut: () -> Void = {}
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() { super.layout(); moved() }
    override func setFrameSize(_ size: NSSize) { super.setFrameSize(size); moved() }
    override func setFrameOrigin(_ origin: NSPoint) { super.setFrameOrigin(origin); moved() }
    /// The page can get its height, and what's around the row its place, after the row itself has been laid out.
    private var isFollowing = false
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); unfollow(); follow() }
    private func follow() {
        guard !isFollowing, rows?.isNew == true, window != nil, let scroll = enclosingScrollView, let page = scroll.documentView else { return }
        isFollowing = true
        var at: NSView? = superview
        while let one = at, one !== scroll.contentView {
            one.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(moved), name: NSView.frameDidChangeNotification, object: one)
            at = one === page ? nil : one.superview
        }
        NotificationCenter.default.addObserver(self, selector: #selector(moved), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
    }
    func unfollow() {
        guard isFollowing else { return }
        isFollowing = false
        for name in [NSView.frameDidChangeNotification, NSView.boundsDidChangeNotification] { NotificationCenter.default.removeObserver(self, name: name, object: nil) }
    }
    @objc private func moved() { follow(); laidOut() }

    fileprivate var scroll: NSScrollView? { enclosingScrollView }
    fileprivate var frames: (row: CGRect, window: CGRect, scroll: NSScrollView, page: CGRect)? {
        guard window != nil, let scroll = enclosingScrollView, let page = scroll.documentView else { return nil }
        let clip = scroll.contentView.bounds, edges = scroll.contentInsets
        return (convert(bounds, to: page), CGRect(x: clip.minX, y: clip.minY + edges.top, width: clip.width, height: clip.height - edges.top - edges.bottom), scroll, page.bounds)
    }
    /// The person is scrolling: then nobody else does.
    var isHeld: Bool { false }
    func bringIntoSight(softly: Bool) {
        guard let (row, window, scroll, page) = frames else { return }
        let clip = scroll.contentView, edges = scroll.contentInsets
        let last = max(page.height + edges.bottom - clip.bounds.height, -edges.top)
        let to = NSPoint(x: clip.bounds.minX, y: min(max(row.midY - window.height / 2 - edges.top, -edges.top), last))
        guard abs(to.y - clip.bounds.minY) > 0.5 else { return }
        guard softly, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { clip.scroll(to: to); scroll.reflectScrolledClipView(clip); return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.4; context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            clip.animator().setBoundsOrigin(to)
            scroll.reflectScrolledClipView(clip)
        }
    }
}
#else
fileprivate final class PartPlace: UIView {
    struct Weak { weak var view: PartPlace? }
    weak var rows: PartRows?
    var laidOut: () -> Void = {}
    override func layoutSubviews() { super.layoutSubviews(); laidOut() }
    /// While the page comes in, its top edge still grows, and SwiftUI moves the rows down with it.
    private var following: [NSKeyValueObservation] = []
    override func didMoveToWindow() {
        super.didMoveToWindow()
        unfollow()
        guard rows?.isNew == true, window != nil, let scroll else { return }
        following = [scroll.observe(\.contentOffset) { [weak self] _, _ in MainActor.assumeIsolated { self?.laidOut() } },
                     scroll.observe(\.contentSize) { [weak self] _, _ in MainActor.assumeIsolated { self?.laidOut() } }]
    }
    func unfollow() { following = [] }

    fileprivate var scroll: UIScrollView? {
        var at = superview
        while let one = at { if let scroll = one as? UIScrollView { return scroll }; at = one.superview }
        return nil
    }
    fileprivate var frames: (row: CGRect, window: CGRect, scroll: UIScrollView, page: CGRect, top: CGFloat)? {
        guard let window, let scroll else { return nil }
        // On its way in, a page doesn't know yet how much its title will cover. The keyboard of the search is on its way out.
        let edges = scroll.adjustedContentInset, isNew = rows?.isNew == true, isSheet = scroll.convert(scroll.bounds.origin, to: nil).y > 1
        let top = isNew ? max(edges.top, (isSheet ? 16 : window.safeAreaInsets.top) + 54) : edges.top, bottom = isNew ? window.safeAreaInsets.bottom : edges.bottom
        // At its top, it stays there while that edge grows.
        let y = scroll.contentOffset.y <= 1 - edges.top ? -top : scroll.contentOffset.y
        return (convert(bounds, to: scroll), CGRect(x: 0, y: y + top, width: scroll.bounds.width, height: scroll.bounds.height - top - bottom), scroll, CGRect(origin: .zero, size: scroll.contentSize), top)
    }
    /// The person is scrolling: then nobody else does.
    var isHeld: Bool { scroll.map { $0.isTracking || $0.isDragging || $0.isDecelerating } ?? false }
    func bringIntoSight(softly: Bool) {
        guard let (row, window, scroll, page, top) = frames else { return }
        let last = page.height - top - window.height
        let to = CGPoint(x: scroll.contentOffset.x, y: max(min(row.midY - window.height / 2 - top, last), -top))
        if abs(to.y - scroll.contentOffset.y) > 0.5 { scroll.setContentOffset(to, animated: softly && !UIAccessibility.isReduceMotionEnabled) }
    }
}
#endif
fileprivate extension PartPlace {
    /// In a bar beside the page, such as the buttons at the bottom of a sheet: always in sight, and nothing to scroll.
    private var isFixed: Bool { window != nil && scroll == nil }
    var isReady: Bool { isFixed ? bounds.height > 0 : frames.map { $0.row.height > 0 && $0.window.height > 0 && $0.page.height > 0 && $0.row.maxY <= $0.page.height + 1 } ?? false }
    var isInSight: Bool { isInSight(margin: -1) }
    /// With a little air around it, or as far as the page goes.
    func isInSight(margin: CGFloat) -> Bool {
        guard let at = frames else { return isFixed }
        let (row, window, page) = (at.row, at.window, at.page)
        return max(row.minY - margin, 0) >= window.minY - 1 && min(row.maxY + margin, page.height) <= window.maxY + 1
    }
}

#if os(macOS)
private struct PartPlaceView: NSViewRepresentable {
    let name: String, rows: PartRows
    func makeNSView(context: Context) -> PartPlace { let view = PartPlace(); rows.add(view, name); return view }
    func updateNSView(_ view: PartPlace, context: Context) { rows.add(view, name) }
}
#else
private struct PartPlaceView: UIViewRepresentable {
    let name: String, rows: PartRows
    func makeUIView(context: Context) -> PartPlace { let view = PartPlace(); view.isUserInteractionEnabled = false; rows.add(view, name); return view }
    func updateUIView(_ view: PartPlace, context: Context) { rows.add(view, name) }
}
#endif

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
