import SwiftUI

// A page of the settings, with its title and top edge. Part of AppParts: change it there, never inside an app.
//
// Mac: nothing at the top at first. Once the page is scrolled, it blurs softly under the window buttons and the small title appears.
// iPhone and iPad: the system's own navigation bar does the same.

struct PartPage<Content: View>: View {
    private let title: String, showsTitle: Bool, content: Content
    /// `showsTitle: false` for a page such as About, which has its own start and puts `.partTopMarker()` on its name.
    init(_ title: LocalizedStringResource, showsTitle: Bool = true, @ViewBuilder content: () -> Content) { self.title = title.text; self.showsTitle = showsTitle; self.content = content() }
    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, showsTitle: Bool = true, @ViewBuilder content: () -> Content) { self.title = String(title); self.showsTitle = showsTitle; self.content = content() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PartStyle.gap) {
                #if os(macOS)
                if showsTitle { PartTitle(title).padding(.bottom, -8) }
                #endif
                content
            }
            .frame(maxWidth: PartStyle.column)
            .padding(.horizontal, PartStyle.margin).padding(.top, 8).padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .partTop(title)
        .partLands()
    }
}

#if os(iOS)
extension View {
    func partTop(_ title: String) -> some View { partSoftTop().navigationTitle(title).navigationBarTitleDisplayMode(.inline) }
    func partTopMarker() -> some View { self }
    /// Left to itself, iOS 27 draws a flat band with a sharp line under a small title and cuts the rows off there.
    func partSoftTop() -> some View { modifier(PartSoftTop()) }
}
private struct PartSoftTop: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) { content.scrollEdgeEffectStyle(.soft, for: .top) } else { content }
    }
}
#else

// MARK: - The top edge on the Mac

@MainActor
private final class PartTopState: ObservableObject {
    @Published var isScrolled = false
    func set(_ scrolled: Bool) { if scrolled != isScrolled { isScrolled = scrolled } }
}
private struct PartTopKey: EnvironmentKey { static let defaultValue: PartTopState? = nil }
private extension EnvironmentValues {
    var partTop: PartTopState? { get { self[PartTopKey.self] } set { self[PartTopKey.self] = newValue } }
}

/// The big title, part of the page. On a page opened from another one with the way back beside it.
struct PartTitle: View {
    let title: String
    @EnvironmentObject private var nav: PartNav
    init(_ title: String) { self.title = title }
    var body: some View {
        HStack(spacing: 6) {
            if !nav.path.isEmpty {
                Button { nav.back() } label: {
                    Image(systemName: "chevron.left").font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary).frame(width: 24, height: 24).contentShape(.rect)
                }
                .buttonStyle(.plain).keyboardShortcut("[").help(partSay("Back (⌘[)", "Zurück (⌘[)")).accessibilityLabel(partSay("Back", "Zurück")).padding(.leading, -7)
            }
            Text(title).font(.system(size: 20, weight: .bold)).accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading).partTopMarker()
    }
}

extension View {
    /// The top edge for a page with a scroll view of its own. `PartPage` has it built in.
    func partTop(_ title: String) -> some View { modifier(PartTop(title: title)) }
    /// Once this view has left the top, the small title takes over.
    func partTopMarker() -> some View { modifier(PartTopMarker()) }
}

private struct PartTopMarker: ViewModifier {
    @Environment(\.partTop) private var state
    func body(content: Content) -> some View {
        content.background { GeometryReader { g in
            let bottom = g.frame(in: .named("partTop")).maxY
            Color.clear.onChange(of: bottom, initial: true) { _, y in state?.set(y < PartTop.height) }
        } }
    }
}

private struct PartTop: ViewModifier {
    /// Level with the window buttons in a window with a compact toolbar.
    static let height: CGFloat = 40
    let title: String
    @StateObject private var state = PartTopState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        // Not `safeAreaBar`: on macOS 26 and 27 its blur stays as a band after scrolling back up. Tested with real scroll events.
        content.modifier(NoSystemEdge()).safeAreaPadding(.top, Self.height)
            .overlay(alignment: .top) { SoftBlur().frame(height: 64).opacity(state.isScrolled ? 1 : 0).allowsHitTesting(false) }
            .overlay(alignment: .top) {
                Text(title).font(.headline).lineLimit(1).opacity(state.isScrolled ? 1 : 0)
                    .frame(maxWidth: .infinity).frame(height: Self.height).padding(.horizontal, 90)
                    .accessibilityHidden(true).allowsHitTesting(false)
            }
            .environment(\.partTop, state)
            .coordinateSpace(.named("partTop"))
            .ignoresSafeArea(.container, edges: .top)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: state.isScrolled)
    }
}
private struct NoSystemEdge: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) { content.scrollEdgeEffectHidden(true, for: .top) } else { content }
    }
}

/// The system's own title bar material, running out softly towards the bottom.
private struct SoftBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .headerView; view.blendingMode = .withinWindow; view.state = .active
        let mask = NSImage(size: NSSize(width: 1, height: 64), flipped: false) { rect in
            NSGradient(colorsAndLocations: (.black.withAlphaComponent(0), 0), (.black.withAlphaComponent(0.6), 0.3), (.black, 0.6), (.black, 1))?.draw(in: rect, angle: 90)
            return true
        }
        mask.resizingMode = .stretch
        view.maskImage = mask
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
#endif
