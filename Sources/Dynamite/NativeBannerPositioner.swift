import ApplicationServices
import Foundation

protocol NativeBannerPositionAccess {
    func position(of element: AXUIElement) -> CGPoint?
    func move(_ element: AXUIElement, to point: CGPoint) -> Bool
}

/// A bounded write budget per native window. macOS 27.2 accepts a move and then
/// immediately undoes it, forever. macOS 27.3 keeps the move, but puts the window
/// back once for every content update (each volume step, and the closing
/// animation), so a lifetime limit would give up in the middle of a swipe.
final class NativeBannerPositioner {
    struct Budget {
        let writes: Double
        let refillPerSecond: Double
        static let fixed = Budget(writes: 4, refillPerSecond: 0)
        /// Above any volume-step rate, far below an immediate-reset loop.
        static let sustained = Budget(writes: 30, refillPerSecond: 15)
        static var current: Budget {
            ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(majorVersion: 27, minorVersion: 3, patchVersion: 0)) ? sustained : fixed
        }
    }
    private struct Entry {
        let element: AXUIElement
        let original: CGPoint
        var available: Double
        var refilled: TimeInterval
        var blocked = false
    }
    private let access: NativeBannerPositionAccess
    private var entries: [CFHashCode: Entry] = [:]
    private let budget: Budget
    private let now: () -> TimeInterval
    private let hiddenPoint = CGPoint(x: -100_000, y: -100_000)
    init(access: NativeBannerPositionAccess = SystemNativeBannerPositionAccess(), budget: Budget = .current,
         now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.access = access; self.budget = budget; self.now = now
    }

    func park(_ element: AXUIElement) -> Bool {
        let key = CFHash(element)
        // An exhausted window must add no more AX reads or writes on callbacks.
        guard !isExhausted(element) else { return false }
        guard let current = access.position(of: element), current.x.isFinite, current.y.isFinite else { return false }
        if entries[key] != nil, Self.isHidden(current) { return true }
        if entries[key] == nil {
            if entries.count >= 20 { removeClosedWindows() }
            guard entries.count < 20 else { return false }
            entries[key] = Entry(element: element, original: current, available: budget.writes, refilled: now())
        }
        guard var entry = entries[key] else { return false }
        let time = now()
        entry.available = min(budget.writes, entry.available + max(0, time - entry.refilled) * budget.refillPerSecond)
        entry.refilled = time
        guard entry.available >= 1 else { entry.blocked = true; entries[key] = entry; return false }
        entry.available -= 1; entries[key] = entry
        guard access.move(element, to: hiddenPoint) else { return false }
        // A failed readback retains the original position for later restoration.
        guard let checked = access.position(of: element) else { return false }
        return Self.isHidden(checked)
    }
    /// A given-up window is no longer observed, so its closing goes unnoticed.
    /// Without this, enough of them would block hiding until the next restart.
    private func removeClosedWindows() {
        entries = entries.filter { !$0.value.blocked || access.position(of: $0.value.element) != nil }
    }
    func owns(_ element: AXUIElement) -> Bool { entries[CFHash(element)] != nil }
    func isExhausted(_ element: AXUIElement) -> Bool { entries[CFHash(element)]?.blocked == true }
    func forget(_ key: CFHashCode) { entries.removeValue(forKey: key) }
    func restore(_ element: AXUIElement) {
        guard let entry = entries.removeValue(forKey: CFHash(element)),
              let current = access.position(of: entry.element), Self.isHidden(current) else { return }
        // Don't write the original position when macOS has already restored it.
        _ = access.move(entry.element, to: entry.original)
    }
    func restoreAll() { for entry in Array(entries.values) { restore(entry.element) } }
    private static func isHidden(_ point: CGPoint) -> Bool { point.x < -90_000 && point.y < -90_000 }
}

private final class SystemNativeBannerPositionAccess: NativeBannerPositionAccess {
    func position(of element: AXUIElement) -> CGPoint? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &raw) == .success,
              let raw, CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        let value = raw as! AXValue
        guard AXValueGetType(value) == .cgPoint else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(value, .cgPoint, &point) ? point : nil
    }
    func move(_ element: AXUIElement, to point: CGPoint) -> Bool {
        var point = point
        guard let value = AXValueCreate(.cgPoint, &point) else { return false }
        return AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value) == .success
    }
}
