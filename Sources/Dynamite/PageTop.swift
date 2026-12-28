#if os(macOS)
import SwiftUI

// The top edge of a settings page on the Mac: nothing there at first, and once the page is scrolled, Apple's own blur with the
// page's title in it. The same file in every app: change it in ~/.claude/skills/apple-release/assets/PageTop.swift and copy it
// from there. For a page beside a sidebar the app draws itself (SidebarSplit.swift); not tested inside a
// NavigationSplitView. iPhone and iPad get the same from the system with a large `.navigationTitle`. Needs macOS 14.
//
//     ScrollView {
//         PageTitle("General")           // the big title, part of the page
//         ...
//     }
//     .pageTop("General")                // the small one that takes over
//
// In a grouped Form the big title is the header of an empty first section, or it sits in a card:
//     Section {} header: { PageTitle("General") }
//
// A page without a big title, such as About, puts `.pageTopMarker()` on the view whose place the small title takes.

@MainActor
private final class PageTopState: ObservableObject {
    @Published var isScrolled = false
    func set(_ scrolled: Bool) { if scrolled != isScrolled { isScrolled = scrolled } }
}
private struct PageTopKey: EnvironmentKey { static let defaultValue: PageTopState? = nil }
private extension EnvironmentValues {
    var pageTop: PageTopState? { get { self[PageTopKey.self] } set { self[PageTopKey.self] = newValue } }
}

struct PageTitle: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title).font(.system(size: 20, weight: .bold)).accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading).pageTopMarker()
    }
}

extension View {
    /// The height of the bar matches the window buttons in a window with a compact toolbar.
    func pageTop(_ title: String, height: CGFloat = 40) -> some View { modifier(PageTop(title: title, height: height)) }
    func pageTopMarker() -> some View { modifier(PageTopMarker()) }
}

private struct PageTopMarker: ViewModifier {
    @Environment(\.pageTop) private var state
    func body(content: Content) -> some View {
        content.background {
            GeometryReader { g in
                let bottom = g.frame(in: .named("pageTop")).maxY
                Color.clear.onChange(of: bottom, initial: true) { _, y in state?.set(y < 40) }
            }
        }
        // Lists take rows away that have left the screen.
        .onDisappear { state?.set(true) }
    }
}

private struct PageTop: ViewModifier {
    let title: String, height: CGFloat
    @StateObject private var state = PageTopState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        Group {
            if #available(macOS 26, *) {
                content.scrollEdgeEffectStyle(.soft, for: .top).safeAreaBar(edge: .top, spacing: 0) { bar }
            } else {
                content.safeAreaInset(edge: .top, spacing: 0) {
                    bar.background { Rectangle().fill(.bar).overlay(alignment: .bottom) { Rectangle().fill(.separator).frame(height: 1) }.opacity(state.isScrolled ? 1 : 0) }
                }
            }
        }
        .environment(\.pageTop, state)
        .coordinateSpace(.named("pageTop"))
        .ignoresSafeArea(.container, edges: .top)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: state.isScrolled)
    }
    private var bar: some View {
        Text(title).font(.headline).lineLimit(1).opacity(state.isScrolled ? 1 : 0)
            .frame(maxWidth: .infinity).frame(height: height).padding(.horizontal, 90)
            .accessibilityHidden(true).allowsHitTesting(false)
    }
}
#endif
