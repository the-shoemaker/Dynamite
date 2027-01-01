import SwiftUI

// Nothing waits for an animation. Part of AppParts: change it there, never inside an app.
//
// While the system slides a full screen cover away, iOS takes no touches at all, for the whole app and for over half a second. Nothing an app
// does to its views changes that. So this cover moves by itself, with the system's own curve: it's taken down at once, and only its picture slides away.
//
//     .partCover(isPresented: $open) { Player() }
//     .partCover(item: $photo) { Photo($0) }
//
// It looks like `.fullScreenCover`. But the page below can be used from the moment it starts to leave, and it turns round where it is when
// it's opened again on the way. `dismiss()` inside works as usual.
//
// With `slidesIn: false` it's simply there, as a welcome at the first start that nobody should see arrive. It still slides away. This takes the place
// of opening it with `disablesAnimations`, which `partCover` doesn't look at.
//
// A cover that fades by itself already, and is taken down without an animation afterwards, only needs this on its content:
//
//     .fullScreenCover(isPresented: $covers) { Player().opacity(shown ? 1 : 0).partLetsThrough(leaving: !shown) }
//
// The place that was just pressed stays shut for a third of a second: the second tap of a double tap on Close would fall on the page below.
// The other rules are in README.md, "Nothing waits for an animation".

extension View {
    /// A full screen cover nobody has to wait for. On the Mac a sheet.
    func partCover<Cover: View>(isPresented: Binding<Bool>, slidesIn: Bool = true, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> Cover) -> some View {
        #if os(iOS)
        modifier(PartCover(isOpen: isPresented, slidesIn: slidesIn, onDismiss: onDismiss, cover: content))
        #else
        sheet(isPresented: isPresented, onDismiss: onDismiss, content: content)
        #endif
    }
    /// The same for a thing that is shown.
    func partCover<Item: Identifiable, Cover: View>(item: Binding<Item?>, slidesIn: Bool = true, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping (Item) -> Cover) -> some View {
        #if os(iOS)
        modifier(PartItemCover(item: item, slidesIn: slidesIn, onDismiss: onDismiss, cover: content))
        #else
        sheet(item: item, onDismiss: onDismiss, content: content)
        #endif
    }
    /// On the content of a full screen cover that fades by itself: the page below can be used from the moment `leaving` is true.
    /// It can't help one that the system slides away, see `partCover`.
    func partLetsThrough(leaving: Bool = false) -> some View {
        #if os(iOS)
        background { PartLeaving(isLeaving: leaving).accessibilityHidden(true) }
        #else
        self
        #endif
    }
}

#if os(iOS)
/// The system loses count when its cover is asked for and sent away at the same time. So each step waits for it to say that the last one is done.
@MainActor private final class PartCoverState: ObservableObject {
    /// The system's cover. It comes without an animation, and what's in it moves by itself.
    @Published private(set) var covers = false
    private(set) var goes = false
    /// Or it's simply there.
    private(set) var slides = true
    private var wanted = false
    private weak var inside: PartLeaving.Watcher?
    private var moves: PartSlide?
    private func cover(_ on: Bool) { var now = Transaction(); now.disablesAnimations = true; withTransaction(now) { covers = on } }
    private func takeDown() { goes = true; cover(false) }

    func open(slides: Bool) {
        wanted = true; self.slides = slides
        // Just being taken down: see `isDown`.
        if !goes, !covers { cover(true) }
    }
    /// Only a picture of it goes, and the cover is gone at once. So everything below can be used, and the next sheet has room.
    func close() {
        wanted = false
        guard inside != nil, !goes else { return }
        moves = moves?.leave(); self.inside = nil; takeDown()
    }
    /// The system's cover is there. It comes from below, or from where its picture still is on the way out.
    func isUp(_ new: PartLeaving.Watcher, _ view: UIView) {
        guard inside == nil, !goes else { return }
        guard wanted else { return takeDown() }
        inside = new
        let slide = PartSlide(view, from: moves); moves = slide
        if slides { slide.move(away: false) } else { slide.stay() }
    }
    func isDown(_ done: (() -> Void)?) {
        inside = nil
        // Not by us: the page it belongs to has gone.
        guard goes else { wanted = false; covers = false; done?(); return }
        guard wanted else { goes = false; done?(); return }
        // Opened again in that very moment.
        DispatchQueue.main.async { self.goes = false; if self.wanted { self.cover(true) } else { done?() } }
    }
}

/// Slides a cover, or its picture. Only the layer moves, as with the system's own covers. The view itself stays in its place: moved for real, or with
/// `.offset`, iOS works out the edges of the screen anew on the way, and title bars sit too high.
@MainActor private final class PartSlide {
    private let view: UIView
    /// How far away, 0 to 1, and how fast.
    private var from = 1.0, to = 1.0, speed = 0.0
    /// Mass 3, stiffness 1000, without swinging: what the system slides with, for as long.
    private static let pull = (1000.0 / 3).squareRoot(), length = 0.5

    init(_ view: UIView, from before: PartSlide? = nil) {
        self.view = view
        if let now = before?.now { to = now.at; speed = now.speed }
        before?.view.removeFromSuperview()
    }
    private var now: (at: Double, speed: Double) {
        guard let moving = view.layer.animation(forKey: "part") else { return (to, speed) }
        let t = moving.beginTime == 0 ? 0 : max(0, view.layer.convertTime(CACurrentMediaTime(), from: nil) - moving.beginTime)
        let start = from - to, push = speed + Self.pull * start, left = exp(-Self.pull * t)
        return (to + (start + push * t) * left, (push - Self.pull * (start + push * t)) * left)
    }
    /// From wherever it is, as fast as it's going.
    func move(away: Bool, then done: (() -> Void)? = nil) {
        let before = now, still = UIAccessibility.isReduceMotionEnabled, way = view.layer.bounds.height
        from = before.at; speed = before.speed; to = away ? 1 : 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [self] in if !away { speed = 0 }; done?() }
        view.layer.opacity = 1
        let new = CASpringAnimation(keyPath: still ? "opacity" : "transform.translation.y")
        new.fromValue = still ? 1 - from : from * way; new.toValue = still ? 1 - to : to * way
        new.mass = 3; new.stiffness = 1000; new.damping = 2 * (3 * 1000.0).squareRoot(); new.initialVelocity = abs(to - from) > 0.0001 ? speed / (to - from) : 0
        new.duration = Self.length; new.fillMode = .both; new.isRemovedOnCompletion = !away
        view.layer.add(new, forKey: "part")
        CATransaction.commit()
    }
    /// It's simply in its place.
    func stay() { to = 0; speed = 0 }
    /// Its picture goes on from here, over everything, and nothing can be pressed in it.
    func leave() -> PartSlide? {
        guard let window = view.window, let picture = view.snapshotView(afterScreenUpdates: false) else { return nil }
        picture.isUserInteractionEnabled = false
        picture.frame = view.convert(view.bounds, to: window)
        window.addSubview(picture)
        let new = PartSlide(picture); (new.to, new.speed) = now
        new.move(away: true) { [weak picture] in picture?.removeFromSuperview() }
        view.layer.removeAnimation(forKey: "part"); view.layer.opacity = 0
        return new
    }
}

private struct PartCover<Cover: View>: ViewModifier {
    @Binding var isOpen: Bool
    let slidesIn: Bool
    let onDismiss: (() -> Void)?
    @ViewBuilder let cover: () -> Cover
    @StateObject private var state = PartCoverState()
    init(isOpen: Binding<Bool>, slidesIn: Bool, onDismiss: (() -> Void)?, cover: @escaping () -> Cover) { _isOpen = isOpen; self.slidesIn = slidesIn; self.onDismiss = onDismiss; self.cover = cover }

    func body(content: Content) -> some View {
        content
            // `dismiss()` inside comes in here. The cover itself stays until it has moved away.
            .fullScreenCover(isPresented: Binding { state.covers } set: { if !$0, !state.goes { isOpen = false } }, onDismiss: { state.isDown(onDismiss) }) {
                PartCoverMoves(state: state, isOpen: isOpen, cover: cover)
            }
            .onChange(of: isOpen, initial: true) { was, now in
                if now { state.open(slides: slidesIn) } else if was { state.close() }
            }
    }
}

private struct PartItemCover<Item: Identifiable, Cover: View>: ViewModifier {
    @Binding var item: Item?
    let slidesIn: Bool
    let onDismiss: (() -> Void)?
    @ViewBuilder let cover: (Item) -> Cover
    @StateObject private var last = Last()
    final class Last: ObservableObject { var item: Item? }
    init(item: Binding<Item?>, slidesIn: Bool, onDismiss: (() -> Void)?, cover: @escaping (Item) -> Cover) { _item = item; self.slidesIn = slidesIn; self.onDismiss = onDismiss; self.cover = cover }

    func body(content: Content) -> some View {
        let shown = item ?? last.item
        content
            .modifier(PartCover(isOpen: Binding { item != nil } set: { if !$0 { item = nil } }, slidesIn: slidesIn, onDismiss: onDismiss) {
                Group { if let shown { cover(shown).id(shown.id) } }
            })
            .onChange(of: item?.id, initial: true) { _, _ in if let now = item { last.item = now } }
    }
}

private struct PartCoverMoves<Cover: View>: View {
    let state: PartCoverState
    let isOpen: Bool
    @ViewBuilder let cover: () -> Cover
    init(state: PartCoverState, isOpen: Bool, cover: @escaping () -> Cover) { self.state = state; self.isOpen = isOpen; self.cover = cover }

    var body: some View {
        cover()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // As the system's cover, which is never see-through.
            .background { Color(uiColor: .systemBackground).ignoresSafeArea() }
            .accessibilityHidden(!isOpen)
            .background { PartLeaving(isLeaving: !isOpen, comesUnseen: state.slides, isUp: { [weak state] in state?.isUp($0, $1) }).accessibilityHidden(true) }
            .presentationBackground(.clear)
    }
}

private struct PartLeaving: UIViewControllerRepresentable {
    let isLeaving: Bool
    /// The cover is on the screen, and is to be moved from here.
    var isUp: ((Watcher, UIView) -> Void)?
    /// Not to be seen before it's where it comes from.
    let comesUnseen: Bool
    init(isLeaving: Bool, comesUnseen: Bool = false, isUp: ((Watcher, UIView) -> Void)? = nil) { self.isLeaving = isLeaving; self.comesUnseen = comesUnseen; self.isUp = isUp }
    func makeUIViewController(context: Context) -> Watcher { let new = Watcher(); new.isUp = isUp; new.comesUnseen = comesUnseen; new.view.isUserInteractionEnabled = false; return new }
    func updateUIViewController(_ watcher: Watcher, context: Context) { watcher.isLeaving = isLeaving }

    final class Watcher: UIViewController {
        var isUp: ((Watcher, UIView) -> Void)?
        var comesUnseen = false
        private var wasUp = false
        var isLeaving = false { didSet { if isLeaving != oldValue { letThrough(isLeaving) } } }
        /// What the system puts over the page below, with everything that's shown in it.
        private weak var cover: UIView?
        private let finger = LastTouch(target: nil, action: nil)

        private var whole: UIViewController { var at: UIViewController = self; while let parent = at.parent { at = parent }; return at }
        /// This one goes, or one it lies on.
        private var isGoing: Bool {
            var at: UIViewController? = whole
            while let one = at { if one.isBeingDismissed { return true }; at = one.presentingViewController }
            return false
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            // Also when it was pulled away and let go again.
            if !isLeaving { letThrough(false) }
            if comesUnseen, !wasUp { whole.view.layer.opacity = 0 }
        }
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            defer { if !wasUp { wasUp = true; isUp?(self, whole.view) } }
            guard whole.presentingViewController != nil, let new = whole.presentationController?.containerView else { return }
            cover = new
            if finger.view !== new { new.addGestureRecognizer(finger) }
            if isLeaving { letThrough(true) }
        }
        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            guard isGoing else { return }
            // Still on the finger: not before that has let go, or it would lose it.
            guard let trip = whole.transitionCoordinator, trip.isInteractive else { return letThrough(true) }
            trip.notifyWhenInteractionChanges { [weak self] in if !$0.isCancelled { self?.letThrough(true) } }
        }

        private func letThrough(_ on: Bool) {
            guard let cover, cover.isUserInteractionEnabled == on else { return }
            cover.isUserInteractionEnabled = !on
            guard on, let window = cover.window, let at = finger.at, CACurrentMediaTime() - at.time < 0.6 else { return }
            let shut = UIView(frame: CGRect(x: at.place.x - 32, y: at.place.y - 32, width: 64, height: 64))
            window.addSubview(shut)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { shut.removeFromSuperview() }
        }
    }

    /// Only looks where fingers come down and never takes a touch from anyone.
    final class LastTouch: UIGestureRecognizer {
        private(set) var at: (place: CGPoint, time: Double)?
        override init(target: Any?, action: Selector?) {
            super.init(target: target, action: action)
            cancelsTouchesInView = false; delaysTouchesEnded = false
        }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            if let touch = touches.first { at = (touch.location(in: nil), CACurrentMediaTime()) }
            state = .failed
        }
    }
}
#endif
