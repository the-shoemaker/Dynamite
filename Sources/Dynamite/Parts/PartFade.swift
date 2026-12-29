import SwiftUI

// How a list ends. Part of AppParts: change it there, never inside an app.
//
// 1. At a real edge (a divider line, the edge of the window, the sheet or a card) it goes right up to it. No fade.
// 2. Where it would just stop on an even ground (under a title, a search field, a pinned row, floating buttons) it fades,
//    and goes on a little way behind that thing, so nobody sees where it ends.
// 3. The fade is long and eased (`PartFade.edge`), never two plain colours in a `LinearGradient`: those show a line at both ends.
// 4. With the window's edge right behind the title, it doesn't go all the way: `rest` stays.
// 5. At rest nothing is pale. The fade comes with the first bit of scrolling, and the last row stops clear of it.
// 6. Sideways the same: a row of chips between a title and a button is a `PartFadingRow`. It's gone before it reaches them, not behind them:
//    there it would run through their words.
//
//     PartFadingScroll(behind: (24, 26)) { rows }          // between a search field and a pinned row, both with .zIndex(1)
//     HStack(spacing: 10) { Text("Seasons"); PartFadingRow { HStack { chips } }; closeButton }
//     list.mask { VStack(spacing: 0) { PartFade.edge(.top).frame(height: PartFade.length); Color.black } }

enum PartFade {
    static let length: CGFloat = 64
    /// What stays of a list behind a title at the very top of the window.
    static let rest = 0.08

    /// Leaves and arrives so gently that the eye finds no edge.
    static func ease(_ x: Double) -> Double { let x = min(max(x, 0), 1); return x * x * x * (x * (x * 6 - 15) + 10) }

    /// For a mask: `rest` at that edge, everything at the other end. `strength` is how much of the fade shows, from 0 to 1.
    static func edge(_ edge: Edge, rest: Double = 0, strength: Double = 1) -> LinearGradient {
        let ends: (UnitPoint, UnitPoint) = switch edge {
        case .top: (.top, .bottom)
        case .bottom: (.bottom, .top)
        case .leading: (.leading, .trailing)
        case .trailing: (.trailing, .leading)
        }
        return LinearGradient(stops: (0...16).map { i in
            let x = Double(i) / 16
            return .init(color: .black.opacity(1 - strength * (1 - rest) * (1 - ease(x))), location: x)
        }, startPoint: ends.0, endPoint: ends.1)
    }
}

/// A row that scrolls sideways between things that stay, such as chips between a title and a button: it runs out softly on the side where there's
/// more. The fade grows with what has gone past that end, so nothing is pale at rest and nothing is ever cut off. Works inside a `ScrollViewReader`.
struct PartFadingRow<Content: View>: View {
    private let length: CGFloat, content: Content
    @StateObject private var ends = Ends()
    private final class Ends: ObservableObject {
        var frame = CGRect.zero, width: CGFloat = 0
        /// How long the fade is at either end.
        @Published var left: CGFloat = 0
        @Published var right: CGFloat = 0
        func set(_ length: CGFloat) {
            // In a narrow row the two never meet.
            let most = min(length, width * 0.4)
            let l = width > 0 ? min(max(-frame.minX * 2, 0), most) : 0, r = width > 0 ? min(max((frame.maxX - width) * 2, 0), most) : 0
            if abs(l - left) > 0.1 || (l == 0 && left != 0) { left = l }
            if abs(r - right) > 0.1 || (r == 0 && right != 0) { right = r }
        }
    }
    init(length: CGFloat = 48, @ViewBuilder content: () -> Content) { self.length = length; self.content = content() }

    var body: some View {
        ScrollView(.horizontal) {
            content.background { GeometryReader { inner in
                Color.clear.onChange(of: inner.frame(in: .named("partRow")), initial: true) { _, new in ends.frame = new; ends.set(length) }
            } }
        }
        .scrollIndicators(.never)
        .coordinateSpace(.named("partRow"))
        .background { GeometryReader { outer in Color.clear.onChange(of: outer.size.width, initial: true) { _, new in ends.width = new; ends.set(length) } } }
        .mask {
            HStack(spacing: 0) {
                PartFade.edge(.leading).frame(width: ends.left)
                Color.black
                PartFade.edge(.trailing).frame(width: ends.right)
            }
        }
    }
}
