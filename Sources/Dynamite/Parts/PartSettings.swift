import SwiftUI

// The settings as a whole. Part of AppParts: change it there, never inside an app.
//
//     PartSettings(nav: nav, groups: [[.init("general", "General", "gearshape"), .init("loupe", "Loupe", "magnifyingglass")]], page: { id in
//         switch id {
//         case "loupe": LoupePage()
//         case "about", "about/privacy", "about/credits", "about/releases": PartAbout(about, page: id)
//         default: GeneralPage()
//         }
//     })
//
// Mac: sidebar with search, About always at the bottom, and the page beside it. Open it with `PartWindow`.
// iPhone and iPad: a list with search that leads to the pages. Goes into the settings sheet as it is.

/// A page in the sidebar. About is added by itself.
struct PartTab: Identifiable, Hashable {
    let id: String, title: String, symbol: String
    /// On iPhone and iPad at the end of the row, for example how much space the downloads take.
    var value: String?
    init(_ id: String, _ title: LocalizedStringResource, _ symbol: String, value: String? = nil) { self.id = id; self.title = title.text; self.symbol = symbol; self.value = value }
    static var about: PartTab { PartTab("about", .ready(partSay("About", "Über")), "info.circle") }
}

struct PartSettings<Page: View>: View {
    @ObservedObject var nav: PartNav
    #if os(macOS)
    @StateObject private var sidebar: SidebarState
    #else
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPresented) private var isPresented
    #endif
    let groups: [[PartTab]]
    let page: (String) -> Page
    /// `defaults`: where the Mac keeps the sidebar's width. Tests pass their own, so they don't touch the real ones.
    init(nav: PartNav, groups: [[PartTab]], defaults: UserDefaults = .standard, @ViewBuilder page: @escaping (String) -> Page) {
        self.nav = nav; self.groups = groups; self.page = page
        #if os(macOS)
        _sidebar = StateObject(wrappedValue: SidebarState(defaults: defaults))
        #endif
        nav.names = Dictionary((groups.flatMap { $0 } + [.about]).map { ($0.id, $0) }) { a, _ in a }
    }

    #if os(macOS)
    var body: some View {
        SidebarSplit(state: sidebar) { PartSidebar(nav: nav, groups: groups) } page: {
            ZStack {
                // Stays where it was scrolled to while a page opened from it is showing.
                layer(nav.tab, isTop: nav.path.isEmpty).id(nav.tab)
                ForEach(nav.path, id: \.self) { layer($0, isTop: $0 == nav.path.last) }
            }
        }
        // Also while the sidebar is closed, where its search field isn't there to listen.
        .background { Button("") { sidebar.setOpen(true); nav.callField() }.keyboardShortcut("f").buttonStyle(.plain).opacity(0).accessibilityHidden(true) }
        .background { PartWindowReader { SidebarState.prepare($0, sidebar) } }
        .environmentObject(nav)
        .onAppear { nav.keep(to: groups.flatMap { $0 }.map(\.id) + ["about"]) }
    }
    private func layer(_ id: String, isTop: Bool) -> some View {
        page(id).frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(isTop ? 1 : 0).allowsHitTesting(isTop).disabled(!isTop).accessibilityHidden(!isTop)
    }
    #else
    var body: some View {
        NavigationStack(path: $nav.path) {
            PartPage(partSay("Settings", "Einstellungen")) {
                // Not by their contents: a card must stay the same one when a value in it changes.
                ForEach(Array((groups + [[.about]]).enumerated()), id: \.offset) { _, group in
                    PartCard(icons: true) { ForEach(group) { PartLink($0.title, $0.symbol, value: $0.value, page: $0.id) } }
                }
            }
            .partSearch(nav)
            .toolbar {
                // In a sheet. The pages opened from here have the way back instead.
                if isPresented {
                    ToolbarItem(placement: .confirmationAction) { Button { dismiss() } label: { Image(systemName: "checkmark") }.accessibilityLabel(partSay("Done", "Fertig")) }
                }
            }
            .navigationDestination(for: String.self) { page($0) }
        }
        .environmentObject(nav)
    }
    #endif
}

#if os(iOS)
extension View {
    /// Search for settings on an iPhone or iPad. While something is typed, the results take the page's place.
    /// `PartSettings` has it built in; this is for settings with a first screen of their own.
    func partSearch(_ nav: PartNav) -> some View { modifier(PartSearch(nav: nav)) }
}
/// The search field on an iPhone or iPad, filled quietly as fields in lists are. The system's own is made of glass, and on the way back
/// to a page with one, the outline of that glass flashes up before the field fades in with the page.
/// It counts for every search field in the app. The settings do it by themselves; an app with a search of its own calls `PartSearchField.makePlain()`
/// in `didFinishLaunching`, because only fields made afterwards follow.
@MainActor enum PartSearchField {
    private static var isPlain = false
    static func makePlain() {
        guard !isPlain else { return }
        isPlain = true
        let size = CGSize(width: 46, height: 44), both = UIImageAsset()
        for style in [UIUserInterfaceStyle.light, .dark] {
            let color = UIColor.tertiarySystemFill.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
            let pill = UIGraphicsImageRenderer(size: size).image { _ in color.setFill(); UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 22).fill() }
                .resizableImage(withCapInsets: UIEdgeInsets(top: 21, left: 22, bottom: 21, right: 22))
            both.register(pill, with: UITraitCollection { $0.userInterfaceStyle = style; $0.displayScale = pill.scale })
        }
        // Stretchable before they go in: stretching the one that comes out would cut it off from the other, and the field kept its fill when light turned to dark.
        UISearchBar.appearance().setSearchFieldBackgroundImage(both.image(with: .current), for: .normal)
    }
}

private struct PartSearch: ViewModifier {
    @ObservedObject var nav: PartNav
    init(nav: PartNav) { self.nav = nav; PartSearchField.makePlain() }
    func body(content: Content) -> some View {
        ZStack {
            content.opacity(nav.isSearching ? 0 : 1).accessibilityHidden(nav.isSearching)
            if nav.isSearching {
                ScrollView {
                    PartHits(nav: nav).padding(.horizontal, PartStyle.margin).padding(.vertical, 8).frame(maxWidth: PartStyle.column).frame(maxWidth: .infinity)
                }
                .partSoftTop().partGround()
            }
        }
        .searchable(text: $nav.text, placement: .navigationBarDrawer(displayMode: .always), prompt: partSay("Search Settings", "Einstellungen durchsuchen"))
        .onSubmit(of: .search) { nav.openChosen() }
    }
}
#endif

// MARK: - What the search found

private struct PartHitSymbol: View {
    let name: String
    /// Grows with the text, as in the cards.
    @ScaledMetric(relativeTo: .body) private var width = PartStyle.icon - 6
    init(name: String) { self.name = name }
    var body: some View { Image(systemName: name).foregroundStyle(.secondary).frame(width: width).accessibilityHidden(true) }
}

/// Two lines, and with very large text as many as it takes.
private struct PartHitLines: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize
    func body(content: Content) -> some View { content.lineLimit(typeSize.isAccessibilitySize ? nil : 2) }
}

struct PartHits: View {
    @ObservedObject var nav: PartNav
    var body: some View {
        if nav.hits.isEmpty {
            Text(partSay("Nothing Found", "Nichts gefunden")).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 24)
        } else {
            VStack(spacing: 2) {
                ForEach(nav.hits) { hit in
                    Button { nav.open(hit.entry) } label: { row(hit) }.buttonStyle(.plain).id(hit.id)
                        .accessibilityAddTraits(hit.id == nav.chosen ? .isSelected : [])
                }
            }
        }
    }
    private func row(_ hit: PartHit) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            PartHitSymbol(name: nav.tabOf(hit.entry.page)?.symbol ?? "gearshape")
            VStack(alignment: .leading, spacing: 2) {
                Text(marked(hit)).modifier(PartHitLines())
                if let line = line(hit) { Text(line).font(.partSmall).foregroundStyle(.secondary).modifier(PartHitLines()) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, 6).frame(minHeight: PartStyle.rowHeight - 6).contentShape(.rect)
        #if os(macOS)
        .background(Color.primary.opacity(hit.id == nav.chosen ? 0.1 : 0), in: .rect(cornerRadius: 9, style: .continuous))
        #endif
    }
    private func line(_ hit: PartHit) -> String? {
        if let needs = hit.entry.needs { return partSay("Shows with “%@”", "Erscheint mit «%@»", needs.title) }
        guard hit.entry.spot != nil else { return nil }
        // The section tells rows with the same name apart, such as "Duration" of twenty activities.
        return [nav.tabOf(hit.entry.page)?.title, hit.entry.section].compactMap { $0 }.joined(separator: " › ")
    }
    /// The letters you typed stand out a little.
    private func marked(_ hit: PartHit) -> AttributedString {
        var text = AttributedString(hit.entry.title)
        for word in nav.text.split(separator: " ") where word.count > 1 {
            if let range = text.range(of: String(word), options: [.caseInsensitive, .diacriticInsensitive]) { text[range].inlinePresentationIntent = .stronglyEmphasized }
        }
        if let because = hit.because { var more = AttributedString("  " + because); more.foregroundColor = .secondary; text += more }
        return text
    }
}

#if os(macOS)

// MARK: - The sidebar on the Mac

/// Drawn here and not a system list, which paints the chosen row blue and flickers when the window comes to the front.
struct PartSidebar: View {
    @ObservedObject var nav: PartNav
    let groups: [[PartTab]]
    @FocusState private var inField: Bool
    @FocusState private var inList: Bool

    var body: some View {
        VStack(spacing: 0) {
            field.padding(.horizontal, 12).padding(.bottom, 6).zIndex(1)
            ScrollViewReader { proxy in
                PartFadingScroll(behind: (22, 26)) {
                    ZStack(alignment: .top) { if nav.isSearching { PartHits(nav: nav).transition(.opacity) } else { pages.transition(.opacity) } }
                        .padding(.horizontal, 12).padding(.vertical, 4)
                        .animation(.easeOut(duration: 0.15), value: nav.isSearching)
                }
                .onChange(of: nav.chosen) { _, id in if nav.isSearching, let id { proxy.scrollTo(id) } }
                // In a low window, the page that is open stays in sight, also when a link, the arrow keys or the search opened it.
                .onChange(of: nav.tab + (nav.isSearching ? "?" : ""), initial: true) { if !nav.isSearching { let tab = nav.tab; Task { proxy.scrollTo("tab " + tab) } } }
            }
            // Always in the same place, however long the list or low the window.
            row(.about).padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 12).zIndex(1)
        }
        .padding(.top, 6)
        .focusable().focused($inList).focusEffectDisabled()
        .onMoveCommand { way in
            let all = groups.flatMap { $0 } + [.about], at = all.firstIndex { $0.id == nav.tab } ?? 0
            if way == .up, at > 0 { nav.open(all[at - 1].id) }
            if way == .down, at < all.count - 1 { nav.open(all[at + 1].id) }
        }
        .background { PartSidebarMaterial().ignoresSafeArea() }
        .onChange(of: nav.fieldCalls) { inField = true }
    }

    private var pages: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(groups, id: \.self) { group in VStack(spacing: 2) { ForEach(group) { tab in
                // Taller than the row, so that it doesn't stop in the fade at the edge.
                row(tab).background { Color.clear.frame(height: 104).id("tab " + tab.id) }
            } } }
        }
    }
    private func row(_ tab: PartTab) -> some View {
        let isOn = nav.tab == tab.id
        return Button { nav.open(tab.id); inList = true } label: {
            HStack(spacing: 9) {
                Image(systemName: tab.symbol).font(.system(size: 13)).frame(width: 18).accessibilityHidden(true)
                Text(tab.title).lineLimit(1)
                Spacer(minLength: 0)
                if nav.dots.contains(tab.id) { Circle().fill(.red).frame(width: 7, height: 7).accessibilityLabel(partSay("Something new", "Etwas Neues")) }
            }
            .padding(.horizontal, 10).frame(height: 30).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(Color.primary.opacity(isOn ? 0.1 : 0), in: .rect(cornerRadius: 9, style: .continuous))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var field: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(partSay("Search", "Suchen"), text: $nav.text).textFieldStyle(.plain).focused($inField)
                .onKeyPress(.downArrow) { nav.move(1); return .handled }
                .onKeyPress(.upArrow) { nav.move(-1); return .handled }
                .onKeyPress(.escape) { if nav.text.isEmpty { inField = false } else { nav.text = "" }; return .handled }
                .onSubmit { nav.openChosen() }
            if !nav.text.isEmpty {
                Button { nav.text = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(.secondary) }
                    .buttonStyle(.plain).accessibilityLabel(partSay("Clear", "Löschen"))
            }
        }
        .padding(.horizontal, 8).frame(height: 28)
        .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 8, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(inField ? AnyShapeStyle(.tint.opacity(0.6)) : AnyShapeStyle(Color.primary.opacity(PartStyle.outline))) }
    }
}

/// A list between two things that stay, such as a search field and a pinned row: it runs out softly at both, never with a hard cut.
/// Only while something lies underneath, so at rest nothing is pale. Also for the sidebar of an app's main window.
///
/// `behind`: how far it goes on behind the thing above and below, where it's all but gone. Those two get `.zIndex(1)`, or the list lies over them.
/// The rule for when a list fades at all is in PartFade.swift.
struct PartFadingScroll<Content: View>: View {
    private let length: CGFloat, behind: (top: CGFloat, bottom: CGFloat), content: Content
    @StateObject private var edges = Edges()
    /// How much of each fade shows, from 0 to 1.
    private final class Edges: ObservableObject {
        @Published var top = 0.0
        @Published var bottom = 0.0
        func set(_ frame: CGRect, in height: CGFloat, _ ramp: CGFloat, _ behind: (top: CGFloat, bottom: CGFloat)) {
            let t = min(max((behind.top - frame.minY) / ramp, 0), 1), b = min(max((frame.maxY - height + behind.bottom) / ramp, 0), 1)
            if t != top { top = t }
            if b != bottom { bottom = b }
        }
    }
    init(length: CGFloat = 40, behind: (top: CGFloat, bottom: CGFloat) = (0, 0), @ViewBuilder content: () -> Content) { self.length = length; self.behind = behind; self.content = content() }

    var body: some View {
        GeometryReader { outer in
            // In a low list the two never meet.
            let height = outer.size.height, top = min(length + behind.top, height * 0.4), bottom = min(length + behind.bottom, height * 0.4)
            ScrollView {
                content.frame(maxWidth: .infinity).background { GeometryReader { inner in
                    Color.clear.onChange(of: [inner.frame(in: .named("partFade")), CGRect(x: 0, y: 0, width: 0, height: height)], initial: true) { _, new in edges.set(new[0], in: new[1].height, length / 2, behind) }
                } }
            }
            .scrollIndicators(.never)
            .contentMargins(.top, behind.top, for: .scrollContent).contentMargins(.bottom, behind.bottom, for: .scrollContent)
            .coordinateSpace(.named("partFade"))
            .mask {
                VStack(spacing: 0) {
                    PartFade.edge(.top, strength: edges.top).frame(height: top)
                    Color.black
                    PartFade.edge(.bottom, strength: edges.bottom).frame(height: bottom)
                }
            }
        }
        .padding(.top, -behind.top).padding(.bottom, -behind.bottom)
    }
}

private struct PartSidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar; view.blendingMode = .behindWindow; view.state = .followsWindowActiveState
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// Hands over the window once, as soon as there is one.
private struct PartWindowReader: NSViewRepresentable {
    let found: (NSWindow) -> Void
    final class Reader: NSView {
        var found: ((NSWindow) -> Void)?
        override func viewDidMoveToWindow() { if let window, let found { self.found = nil; found(window) } }
    }
    func makeNSView(context: Context) -> Reader { let view = Reader(); view.found = found; return view }
    func updateNSView(_ view: Reader, context: Context) {}
}

// MARK: - The window on the Mac

/// The settings window: opens where it was, never smaller than its pages need, and its sidebar slides without a glitch.
///
///     let settings = PartWindow(title: "EyeDrop Settings", nav: nav) { PartSettings(nav: nav, groups: groups) { page($0) } }
///     settings.show()            // or settings.show("about")
@MainActor
final class PartWindow: NSObject, NSWindowDelegate {
    private(set) var window: NSWindow?
    private let title: String, nav: PartNav, defaults: UserDefaults, maxWidth: CGFloat, level: NSWindow.Level, kind: NSWindow.Type, content: () -> AnyView
    /// For an app without a Dock icon that wants one while its settings are open.
    var opened: () -> Void = {}, closed: () -> Void = {}

    /// Tests bring the window up their own way, for example behind the desktop picture.
    var present: ((NSWindow) -> Void)?

    /// `level`: `.floating` for an app whose own window can stay on top, or this one would open behind it.
    /// With `defaults` of its own, for tests, the window's place isn't remembered.
    init(title: String, nav: PartNav, defaults: UserDefaults = .standard, maxWidth: CGFloat = .infinity, level: NSWindow.Level = .normal, kind: NSWindow.Type = NSWindow.self, @ViewBuilder content: @escaping () -> some View) {
        self.title = title; self.nav = nav; self.defaults = defaults; self.maxWidth = maxWidth; self.level = level; self.kind = kind; self.content = { AnyView(content()) }
    }

    func show(_ page: String? = nil) {
        if let page { nav.text = ""; nav.open(page) }
        let window = window ?? make()
        self.window = window
        if window.isMiniaturized { window.deminiaturize(nil) }
        opened()
        if let present { present(window); return }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func make() -> NSWindow {
        let window = kind.init(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = title
        window.identifier = NSUserInterfaceItemIdentifier("settings")
        window.isReleasedWhenClosed = false
        window.level = level
        window.collectionBehavior.insert(.fullScreenNone)
        // The limits belong to the content: set on the window, SwiftUI takes them away again.
        let host = NSHostingView(rootView: content().frame(minWidth: 660, maxWidth: maxWidth, minHeight: 440, maxHeight: .infinity))
        host.sizingOptions = [.minSize, .maxSize]
        window.contentView = host
        window.setContentSize(NSSize(width: 800, height: 600))
        if defaults !== UserDefaults.standard { window.center() } else {
            if !window.setFrameUsingName("settings") { window.center() }
            window.setFrameAutosaveName("settings")
        }
        window.delegate = self
        // Otherwise the search field has the keyboard at once.
        window.makeFirstResponder(nil)
        return window
    }
    func windowWillClose(_ notification: Notification) { nav.text = ""; closed() }
}
#endif
