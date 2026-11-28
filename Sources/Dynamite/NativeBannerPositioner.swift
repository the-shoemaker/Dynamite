import ApplicationServices
import Foundation

protocol NativeBannerPositionAccess {
    func position(of element: AXUIElement) -> CGPoint?
    func move(_ element: AXUIElement, to point: CGPoint) -> Bool
}

/// One bounded attempt budget per native window lifetime. macOS may accept a
/// move then immediately undo it, producing another AXMoved notification.
final class NativeBannerPositioner {
    private struct Entry {
        let element: AXUIElement
        let original: CGPoint
        var writes = 0
        var blocked = false
    }
    private let access: NativeBannerPositionAccess
    private var entries: [CFHashCode: Entry] = [:]
    private let maximumWrites = 4
    private let hiddenPoint = CGPoint(x: -100_000, y: -100_000)
    init(access: NativeBannerPositionAccess = SystemNativeBannerPositionAccess()) { self.access = access }

    func park(_ element: AXUIElement) -> Bool {
        let key = CFHash(element)
        // An exhausted window must add no more AX reads or writes on callbacks.
        guard !isExhausted(element) else { return false }
        guard let current = access.position(of: element), current.x.isFinite, current.y.isFinite else { return false }
        if entries[key] != nil, Self.isHidden(current) { return true }
        if let entry = entries[key], entry.writes >= maximumWrites {
            entries[key]?.blocked = true
            return false
        }
        if entries[key] == nil {
            guard entries.count < 20 else { return false }
            entries[key] = Entry(element: element, original: current)
        }
        guard var entry = entries[key] else { return false }
        entry.writes += 1; entries[key] = entry
        guard access.move(element, to: hiddenPoint) else { return false }
        // A failed readback retains the original position for later restoration.
        guard let checked = access.position(of: element) else { return false }
        return Self.isHidden(checked)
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
