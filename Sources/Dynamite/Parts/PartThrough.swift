import SwiftUI

// Nothing waits for an animation. Part of AppParts: change it there, never inside an app.
//
// The system's sheets let touches through to the page below as soon as they start to go. Its full screen covers don't: the page below
// can't be pressed until they're gone, and that's another moment after they have left the screen. This gives them the manners of a sheet:
//
//     .fullScreenCover(isPresented: $open) { Player().partLetsThrough() }
//
// One that fades away by itself and is only taken down afterwards says when it starts to leave, and when it comes back after all:
//
//     .fullScreenCover(isPresented: $covers) { Player().opacity(shown ? 1 : 0).partLetsThrough(leaving: !shown) }
//
// The place that was just pressed stays shut for a third of a second: the second tap of a double tap on Close would fall on the page below.
// The other rules are in README.md, "Nothing waits for an animation".

extension View {
    /// On the content of a full screen cover: the page below can be used from the moment this one starts to leave.
    func partLetsThrough(leaving: Bool = false) -> some View {
        #if os(iOS)
        background { PartLeaving(isLeaving: leaving).accessibilityHidden(true) }
        #else
        self
        #endif
    }
}

#if os(iOS)
private struct PartLeaving: UIViewControllerRepresentable {
    let isLeaving: Bool
    init(isLeaving: Bool) { self.isLeaving = isLeaving }
    func makeUIViewController(context: Context) -> Watcher { let new = Watcher(); new.view.isUserInteractionEnabled = false; return new }
    func updateUIViewController(_ watcher: Watcher, context: Context) { watcher.isLeaving = isLeaving }

    final class Watcher: UIViewController {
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
        }
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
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
