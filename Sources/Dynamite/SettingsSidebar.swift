import IslandCore
import SwiftUI

// Property-wrapper spelling avoids the newer SDK's optional State macro plugin.
private typealias ViewState<Value> = SwiftUI.State<Value>

/// The rows are drawn here because the system list repaints its selection
/// whenever the window comes to the front.
struct SettingsSidebar: View {
    @Binding var page: SettingsPage
    let state: SettingsSidebarState
    @ObservedObject var search: SettingsSearch

    var body: some View {
        VStack(spacing: 8) {
            SettingsSearchField(search: search)
            ScrollViewReader { proxy in
                ScrollView {
                    if search.isOn { SettingsHits(search: search) }
                    else { VStack(spacing: 2) { ForEach(SettingsPage.allCases.filter { $0 != .about }) { SettingsSidebarRow(item: $0, page: $page) } } }
                }
                .scrollIndicators(.never)
                .onChange(of: search.chosen) { _, id in if search.isOn, let id { proxy.scrollTo(id) } }
            }
            SettingsSidebarRow(item: .about, page: $page) { state.aboutPage = nil }
        }
        .padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { SettingsSidebarMaterial().ignoresSafeArea() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Settings sections")
    }
}

private struct SettingsSidebarRow: View {
    let item: SettingsPage
    @Binding var page: SettingsPage
    var opened: () -> Void = {}
    @ViewState<Bool> private var hovering = false
    var body: some View {
        let selected = page == item
        Button { page = item; opened() } label: {
            HStack(spacing: 9) {
                // One width for every icon, so the titles line up.
                Image(systemName: item.symbol).font(.system(size: 13)).frame(width: 20)
                    .foregroundStyle(selected ? .primary : .secondary)
                Text(item.title).lineLimit(1)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(.primary.opacity(selected ? 0.1 : hovering ? 0.045 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The page title sits in the content, and rows fade out beneath it.
struct SettingsHeading: ViewModifier {
    let title: String
    /// For a page that was opened from another one.
    var back: (() -> Void)?
    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 8) {
                if let back {
                    Button(action: back) {
                        Image(systemName: "chevron.left").font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary)
                            .frame(width: 24, height: 24).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).keyboardShortcut("[").help("Back (⌘[)").accessibilityLabel("Back")
                    .padding(.leading, -8)
                }
                Text(title).font(.system(size: 20, weight: .bold)).accessibilityAddTraits(.isHeader)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 26).padding(.bottom, 6)
            .background { SettingsTopFade().padding(.bottom, -18).ignoresSafeArea(edges: .top) }
        }
    }
}

/// The window's own color, fading out downward.
private struct SettingsTopFade: View {
    var body: some View {
        let base = Color(nsColor: .windowBackgroundColor)
        LinearGradient(stops: [.init(color: base, location: 0), .init(color: base, location: 0.7),
                               .init(color: base.opacity(0.5), location: 0.86), .init(color: base.opacity(0), location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Clear up to the top edge of the window. Only the first points scrolled bring in the
/// background, so nothing runs through the window buttons, and it goes again at the top.
struct SettingsClearTopScroll<Content: View>: View {
    @ViewBuilder let content: Content
    /// 0 at the top, 1 once scrolled. Stays put from then on, so scrolling itself redraws nothing.
    @ViewState<CGFloat> private var shown = 0

    var body: some View {
        GeometryReader { outer in
            ScrollView { content.modifier(OldScrollReader(top: outer.frame(in: .global).minY, shown: $shown)) }
                .modifier(ScrollReader(shown: $shown))
                .overlay(alignment: .top) {
                    SettingsTopFade().frame(height: outer.safeAreaInsets.top + 14)
                        .offset(y: -outer.safeAreaInsets.top).opacity(shown)
                }
        }
    }
}

private func clearTopShare(_ y: CGFloat) -> CGFloat { min(max(y / 28, 0), 1) }

private struct ScrollReader: ViewModifier {
    @Binding var shown: CGFloat
    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { clearTopShare($0.contentOffset.y + $0.contentInsets.top) } action: { _, value in shown = value }
        } else { content }
    }
}

/// macOS 14: where the content is, compared with where it starts.
private struct OldScrollReader: ViewModifier {
    let top: CGFloat
    @Binding var shown: CGFloat
    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 15.0, *) { content } else {
            content.background { GeometryReader { inner in
                Color.clear.onChange(of: clearTopShare(top - inner.frame(in: .global).minY)) { _, value in shown = value }
            } }
        }
    }
}

/// The desktop's colors shine through, thinner toward the page.
private struct SettingsSidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .active
        view.maskImage = Self.mask
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
    private static let mask: NSImage = {
        let image = NSImage(size: NSSize(width: 220, height: 4), flipped: false) { rect in
            // Eased, so no edge shows.
            let colors = (0...10).map { step in
                let x = CGFloat(step) / 10
                return NSColor.black.withAlphaComponent(0.72 - 0.30 * x * x * (3 - 2 * x))
            }
            NSGradient(colors: colors)?.draw(in: rect, angle: 0)
            return true
        }
        image.resizingMode = .stretch
        return image
    }()
}

/// Whether the sidebar is open and how wide it is, kept between launches.
final class SettingsSidebarState: ObservableObject {
    static let usualWidth: CGFloat = 200
    static let widths: ClosedRange<CGFloat> = 170...280
    private let defaults: UserDefaults
    let search = SettingsSearch()
    /// A page opened from About, in its place.
    enum AboutPage { case privacy, licenses, releases }
    @Published var aboutPage: AboutPage?
    @Published var isOpen: Bool { didSet { defaults.set(!isOpen, forKey: "settings.sidebarClosed") } }
    @Published var width: CGFloat { didSet { defaults.set(Double(width), forKey: "settings.sidebarWidth") } }
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isOpen = !defaults.bool(forKey: "settings.sidebarClosed")
        let saved = defaults.double(forKey: "settings.sidebarWidth")
        width = saved > 0 ? min(max(saved, Self.widths.lowerBound), Self.widths.upperBound) : Self.usualWidth
    }
    func toggle() {
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(calm ? nil : .smooth(duration: 0.3)) { isOpen.toggle() }
    }
    func restoreUsualWidth() {
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(calm ? nil : .smooth(duration: 0.28)) { width = Self.usualWidth }
    }
}

/// Sidebar and page side by side. While the system's split view slides open it
/// keeps the page at its old width, which covers half the sidebar until the end
/// and then jumps. Here both follow every frame.
struct SettingsSplit<Page: View>: View {
    @ObservedObject var state: SettingsSidebarState
    @Binding var page: SettingsPage
    @ViewBuilder var detail: Page

    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebar(page: $page, state: state, search: state.search)
                .disabled(!state.isOpen)
                .frame(width: state.width)
                .overlay(alignment: .trailing) { Rectangle().fill(.separator).frame(width: 1).ignoresSafeArea() }
                .frame(width: state.isOpen ? state.width : 0, alignment: .trailing)
                .allowsHitTesting(state.isOpen).accessibilityHidden(!state.isOpen)
            detail
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .background { Color(nsColor: .windowBackgroundColor).ignoresSafeArea() }
                .overlay(alignment: .leading) { if state.isOpen { SettingsSidebarEdge(state: state).frame(width: 9).offset(x: -5).accessibilityHidden(true) } }
        }
        // Here and not in the sidebar, so it also works while that is closed.
        .background {
            Button("Search settings") {
                if !state.isOpen { state.toggle() }
                state.search.focus()
            }
            .keyboardShortcut("f").buttonStyle(.plain).opacity(0).accessibilityHidden(true)
        }
    }
}

/// Drag to resize; a double click brings back the usual width.
private struct SettingsSidebarEdge: NSViewRepresentable {
    let state: SettingsSidebarState
    func makeNSView(context: Context) -> Handle { Handle(state: state) }
    func updateNSView(_ view: Handle, context: Context) {}

    final class Handle: NSView {
        private let state: SettingsSidebarState
        private var start: (pointer: CGFloat, width: CGFloat)?
        init(state: SettingsSidebarState) { self.state = state; super.init(frame: .zero) }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
        override func mouseDown(with event: NSEvent) {
            guard event.clickCount < 2 else {
                start = nil
                state.restoreUsualWidth()
                return
            }
            start = (event.locationInWindow.x, state.width)
        }
        override func mouseDragged(with event: NSEvent) {
            guard let start else { return }
            let range = SettingsSidebarState.widths
            state.width = min(max(start.width + event.locationInWindow.x - start.pointer, range.lowerBound), range.upperBound)
        }
        override func mouseUp(with event: NSEvent) { start = nil }
    }
}

/// The sidebar button, at a fixed place beside the window buttons. The system's
/// own one sits in the toolbar and jumps into an overflow menu at the far right
/// whenever the sidebar slides open.
final class SettingsSidebarToggle: NSTitlebarAccessoryViewController {
    private let state: SettingsSidebarState
    init(state: SettingsSidebarState) {
        self.state = state
        super.init(nibName: nil, bundle: nil)
        layoutAttribute = .leading
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }
    override func loadView() {
        let button = NSButton(image: NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: "Toggle Sidebar") ?? NSImage(),
                              target: self, action: #selector(toggle))
        button.isBordered = false
        button.symbolConfiguration = .init(pointSize: 15, weight: .regular)
        button.contentTintColor = .secondaryLabelColor
        button.keyEquivalent = "s"
        button.keyEquivalentModifierMask = [.command, .control]
        button.toolTip = "Show or hide the sidebar (⌃⌘S)"
        button.frame = NSRect(x: 6, y: 0, width: 32, height: 28)
        let container = Container(frame: NSRect(x: 0, y: 0, width: 44, height: 28))
        container.addSubview(button)
        view = container
    }
    @objc private func toggle() { state.toggle() }

    /// Level with the window buttons, whatever height the title bar has.
    private final class Container: NSView {
        override func layout() {
            super.layout()
            guard let button = subviews.first, let close = window?.standardWindowButton(.closeButton) else { return }
            button.frame.origin.y = convert(NSPoint(x: 0, y: close.bounds.midY), from: close).y - button.frame.height / 2
        }
    }
}
