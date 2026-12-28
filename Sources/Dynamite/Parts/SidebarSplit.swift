#if os(macOS)
import AppKit
import SwiftUI

// A settings window's sidebar that slides open and shut without glitches. Part of AppParts:
// change it there, never inside an app. Needs macOS 14.
//
// PartSettings has it built in. The size limits of the window go around it with `.frame(minWidth:…)`, together with
// `sizingOptions = [.minSize, .maxSize]` on the NSHostingView. Around a NavigationSplitView the same limits cause the glitch.

/// Whether the sidebar is open and how wide it is, kept between launches.
@MainActor
final class SidebarState: ObservableObject {
    let usual: CGFloat, widths: ClosedRange<CGFloat>
    /// The page keeps at least this much. In a small window the sidebar is shown narrower, its own width comes back with the room.
    let leastPage: CGFloat
    /// How wide sidebar and page are together.
    @Published fileprivate(set) var room = CGFloat.infinity
    private var most: CGFloat { max(widths.lowerBound, min(widths.upperBound, room - leastPage)) }
    var shownWidth: CGFloat { min(width, most) }
    private let defaults: UserDefaults, key: String
    @Published private(set) var isOpen: Bool
    @Published private(set) var width: CGFloat

    init(usual: CGFloat = 200, widths: ClosedRange<CGFloat> = 170...300, leastPage: CGFloat = 430, defaults: UserDefaults = .standard, key: String = "settingsSidebar") {
        self.usual = usual; self.widths = widths; self.leastPage = leastPage; self.defaults = defaults; self.key = key
        isOpen = !defaults.bool(forKey: key + "Closed")
        let kept = defaults.double(forKey: key + "Width")
        width = kept > 0 ? min(max(kept, widths.lowerBound), widths.upperBound) : usual
    }

    func toggle() { setOpen(!isOpen) }
    func setOpen(_ open: Bool) {
        guard open != isOpen else { return }
        defaults.set(!open, forKey: key + "Closed")
        withAnimation(Self.motion) { isOpen = open }
    }
    /// While dragging: follows the pointer, without animation.
    func resize(to wanted: CGFloat) {
        let new = min(max(wanted, widths.lowerBound), most)
        guard new != width else { return }
        width = new
    }
    func keepWidth() { defaults.set(Double(width), forKey: key + "Width") }
    func restoreUsualWidth() { withAnimation(Self.motion) { width = usual }; keepWidth() }

    private static var motion: Animation? {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .smooth(duration: 0.3)
    }

    /// Clear title bar with room for the button, which stands still beside the window buttons.
    static func prepare(_ window: NSWindow, _ state: SidebarState) {
        window.styleMask.insert(.fullSizeContentView)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        if window.toolbar == nil { window.toolbar = NSToolbar(identifier: "sidebar.split") } // empty: gives the window buttons their usual room
        window.toolbarStyle = .unifiedCompact
        window.addTitlebarAccessoryViewController(SidebarToggle(state: state))
    }
}

/// Sidebar and page side by side. Both follow every frame of the slide, so the page is never cut off.
struct SidebarSplit<Rows: View, Page: View>: View {
    @ObservedObject var state: SidebarState
    @ViewBuilder var rows: Rows
    @ViewBuilder var page: Page

    var body: some View {
        HStack(spacing: 0) {
            rows
                .frame(width: state.shownWidth)
                .frame(maxHeight: .infinity, alignment: .top)
                .overlay(alignment: .trailing) { Rectangle().fill(.separator).frame(width: 1).ignoresSafeArea() }
                // It slides out to the left at its full width: nothing in it wraps or gets squeezed.
                .frame(width: state.isOpen ? state.shownWidth : 0, alignment: .trailing)
                .disabled(!state.isOpen).allowsHitTesting(state.isOpen).accessibilityHidden(!state.isOpen)
            page
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .background { Color(nsColor: .windowBackgroundColor).ignoresSafeArea() }
                .overlay(alignment: .leading) {
                    if state.isOpen { SidebarEdgeHandle(state: state).frame(width: 9).offset(x: -5).accessibilityHidden(true) }
                }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { if $0 > 0, $0 != state.room { state.room = $0 } }
    }
}

/// Drag to resize, double-click for the usual width.
private struct SidebarEdgeHandle: NSViewRepresentable {
    let state: SidebarState
    func makeNSView(context: Context) -> Handle { Handle(state: state) }
    func updateNSView(_ view: Handle, context: Context) {}

    final class Handle: NSView {
        private let state: SidebarState
        private var start: (pointer: CGFloat, width: CGFloat)?
        init(state: SidebarState) { self.state = state; super.init(frame: .zero) }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount >= 2 { start = nil; state.restoreUsualWidth() } else { start = (event.locationInWindow.x, state.shownWidth) }
        }
        override func mouseDragged(with event: NSEvent) {
            if let start { state.resize(to: start.width + event.locationInWindow.x - start.pointer) }
        }
        override func mouseUp(with event: NSEvent) { if start != nil { start = nil; state.keepWidth() } }
    }
}

/// The sidebar button. Not in the toolbar, where the system would move it around.
private final class SidebarToggle: NSTitlebarAccessoryViewController {
    private let state: SidebarState
    init(state: SidebarState) { self.state = state; super.init(nibName: nil, bundle: nil); layoutAttribute = .leading }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

    override func loadView() {
        let button = NSButton(image: NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: partSay("Show or hide the sidebar", "Seitenleiste ein- oder ausblenden")) ?? NSImage(),
                              target: self, action: #selector(toggle))
        button.isBordered = false
        button.symbolConfiguration = .init(pointSize: 15, weight: .regular)
        button.contentTintColor = .secondaryLabelColor
        button.keyEquivalent = "s"
        button.keyEquivalentModifierMask = [.command, .control]
        button.toolTip = partSay("Show or hide the sidebar", "Seitenleiste ein- oder ausblenden") + " (⌃⌘S)"
        button.frame = NSRect(x: 6, y: 0, width: 32, height: 28)
        let holder = Holder(frame: NSRect(x: 0, y: 0, width: 44, height: 28))
        holder.addSubview(button)
        view = holder
    }
    /// Pressed with the keyboard, the button flashes first and holds everything up. The slide starts after that.
    @objc private func toggle() { DispatchQueue.main.async { self.state.toggle() } }

    /// Level with the window buttons, whatever height the title bar has.
    private final class Holder: NSView {
        override func layout() {
            super.layout()
            guard let button = subviews.first, let close = window?.standardWindowButton(.closeButton) else { return }
            button.frame.origin.y = convert(NSPoint(x: 0, y: close.bounds.midY), from: close).y - button.frame.height / 2
        }
    }
}
#endif
