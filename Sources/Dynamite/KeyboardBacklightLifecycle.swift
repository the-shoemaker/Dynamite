import AppKit

/// macOS restores keyboard illumination after the display wakes or the login
/// window closes. Reopen the monitor after that restoration so its first
/// reading becomes a quiet baseline.
final class KeyboardBacklightLifecycle {
    static let screenLocked = Notification.Name("com.apple.screenIsLocked")
    static let screenUnlocked = Notification.Name("com.apple.screenIsUnlocked")

    private enum Blocker { case sleep, display, lock, session }
    private let workspace: NotificationCenter
    private let distributed: NotificationCenter
    private let settlingTime: TimeInterval
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var blockers: Set<Blocker> = []
    private var resume: DispatchWorkItem?
    private(set) var allowsMonitoring = false
    var onAvailabilityChanged: (() -> Void)?

    init(workspace: NotificationCenter = NSWorkspace.shared.notificationCenter,
         distributed: NotificationCenter = DistributedNotificationCenter.default(),
         settlingTime: TimeInterval = 1.5) {
        self.workspace = workspace
        self.distributed = distributed
        self.settlingTime = settlingTime
    }

    func start() {
        guard observers.isEmpty else { return }
        allowsMonitoring = true
        observe(workspace, NSWorkspace.screensDidSleepNotification, blocker: .display, blocked: true)
        observe(workspace, NSWorkspace.screensDidWakeNotification, blocker: .display, blocked: false)
        observe(workspace, NSWorkspace.sessionDidResignActiveNotification, blocker: .session, blocked: true)
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification, blocker: .session, blocked: false)
        observe(distributed, Self.screenLocked, blocker: .lock, blocked: true)
        observe(distributed, Self.screenUnlocked, blocker: .lock, blocked: false)
    }

    func stop() {
        resume?.cancel()
        resume = nil
        observers.forEach { $0.0.removeObserver($0.1) }
        observers.removeAll()
        blockers.removeAll()
        allowsMonitoring = false
    }

    func systemWillSleep() { update(.sleep, blocked: true) }
    func systemDidWake() { update(.sleep, blocked: false) }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, blocker: Blocker, blocked: Bool) {
        let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            self?.update(blocker, blocked: blocked)
        }
        observers.append((center, observer))
    }

    private func update(_ blocker: Blocker, blocked: Bool) {
        guard !observers.isEmpty else { return }
        resume?.cancel()
        resume = nil
        if blocked { blockers.insert(blocker) }
        else { blockers.remove(blocker) }
        if allowsMonitoring {
            allowsMonitoring = false
            onAvailabilityChanged?()
        }
        guard blockers.isEmpty else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.blockers.isEmpty else { return }
            self.resume = nil
            self.allowsMonitoring = true
            self.onAvailabilityChanged?()
        }
        resume = work
        DispatchQueue.main.asyncAfter(deadline: .now() + settlingTime, execute: work)
    }
}
