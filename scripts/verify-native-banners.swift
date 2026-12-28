import ApplicationServices
import Foundation

private final class Access: NativeBannerPositionAccess {
    var positions: [CFHashCode: CGPoint] = [:]
    var writes: [(CFHashCode, CGPoint)] = []
    var reads = 0
    var acceptsWrites = true
    var resetsAfterWrite = false
    var missingReadback = false
    func position(of element: AXUIElement) -> CGPoint? {
        reads += 1
        if missingReadback, !writes.isEmpty { return nil }
        return positions[CFHash(element)]
    }
    func move(_ element: AXUIElement, to point: CGPoint) -> Bool {
        writes.append((CFHash(element), point))
        guard acceptsWrites else { return false }
        if !resetsAfterWrite { positions[CFHash(element)] = point }
        return true
    }
    func window(_ number: Int32, at point: CGPoint = CGPoint(x: 844, y: 39)) -> AXUIElement {
        let element = AXUIElementCreateApplication(number + 10_000)
        positions[CFHash(element)] = point
        return element
    }
}

@main struct VerifyNativeBanners {
    static func main() {
        // A normal hide remains stable through repeated callbacks and restores once.
        do {
            let access = Access(); let element = access.window(1)
            let positioner = NativeBannerPositioner(access: access, budget: .fixed)
            assert(positioner.park(element))
            for _ in 0..<100_000 { assert(positioner.park(element)) }
            assert(access.writes.count == 1)
            positioner.restore(element)
            assert(access.positions[CFHash(element)] == CGPoint(x: 844, y: 39))
            assert(access.writes.count == 2 && !positioner.owns(element))
            positioner.restore(element)
            assert(access.writes.count == 2)
        }
        // Reproduce 27.2's accept-then-reset loop, and separately denied writes.
        // Exhausted callbacks must perform neither AX reads nor position writes.
        for denied in [false, true] {
            let access = Access(); access.acceptsWrites = !denied; access.resetsAfterWrite = !denied
            let element = access.window(2)
            let positioner = NativeBannerPositioner(access: access, budget: .fixed)
            for _ in 0..<10 { assert(!positioner.park(element)) }
            let reads = access.reads
            for _ in 0..<100_000 { assert(!positioner.park(element)) }
            assert(access.writes.count == 4 && access.reads == reads && positioner.isExhausted(element))
            positioner.restore(element)
            assert(access.writes.count == 4) // macOS had already put it back.
        }
        // Four legitimate relocations may succeed. The fourth successful hide
        // must not be reported as failed merely because its write budget is used.
        do {
            let access = Access(); let element = access.window(3)
            let positioner = NativeBannerPositioner(access: access, budget: .fixed)
            for _ in 0..<4 {
                access.positions[CFHash(element)] = CGPoint(x: 100, y: 50)
                assert(positioner.park(element))
            }
            assert(positioner.park(element) && !positioner.isExhausted(element))
            access.positions[CFHash(element)] = CGPoint(x: 100, y: 50)
            assert(!positioner.park(element) && positioner.isExhausted(element))
            assert(access.writes.count == 4)
        }
        // 27.3 puts the window back once per update. A long swipe (20 steps a
        // second for a minute with short pauses) must stay hidden throughout...
        do {
            let access = Access(); let element = access.window(8)
            var time: TimeInterval = 0
            let positioner = NativeBannerPositioner(access: access, budget: .sustained, now: { time })
            for step in 0..<1_200 {
                access.positions[CFHash(element)] = CGPoint(x: 844, y: 39)
                assert(positioner.park(element))
                time += step % 10 == 9 ? 0.4 : 0.05
            }
            assert(access.writes.count == 1_200 && !positioner.isExhausted(element))
        }
        // ...while an immediate-reset loop still stops for good within a second.
        do {
            let access = Access(); access.resetsAfterWrite = true
            let element = access.window(9)
            var time: TimeInterval = 0
            let positioner = NativeBannerPositioner(access: access, budget: .sustained, now: { time })
            for _ in 0..<100 { assert(!positioner.park(element)); time += 0.005 }
            assert(positioner.isExhausted(element) && access.writes.count < 40)
            let writes = access.writes.count, reads = access.reads
            time += 60
            for _ in 0..<1_000 { assert(!positioner.park(element)) }
            assert(access.writes.count == writes && access.reads == reads)
        }
        // Readback failures keep the original position for shutdown restoration.
        do {
            let access = Access(); let element = access.window(4)
            let positioner = NativeBannerPositioner(access: access, budget: .fixed)
            access.missingReadback = true
            assert(!positioner.park(element) && positioner.owns(element))
            access.missingReadback = false
            positioner.restore(element)
            assert(access.positions[CFHash(element)] == CGPoint(x: 844, y: 39))
        }
        // Destruction never writes, and a fresh window gets its own budget.
        do {
            let access = Access(); let element = access.window(5)
            let positioner = NativeBannerPositioner(access: access, budget: .fixed)
            assert(positioner.park(element))
            positioner.forget(CFHash(element)); positioner.restore(element)
            assert(access.writes.count == 1)
            let next = access.window(6)
            assert(positioner.park(next))
            positioner.restoreAll()
            assert(!positioner.owns(next) && access.writes.count == 3)
        }
        // Invalid reads don't acquire ownership. Lost destruction events cannot
        // grow the retained window set without a bound.
        do {
            let access = Access(); let positioner = NativeBannerPositioner(access: access, budget: .fixed)
            let invalid = access.window(7, at: CGPoint(x: CGFloat.nan, y: 0))
            assert(!positioner.park(invalid) && !positioner.owns(invalid) && access.writes.isEmpty)
            let elements = (100..<121).map { access.window(Int32($0)) }
            for element in elements.prefix(20) { assert(positioner.park(element)) }
            assert(!positioner.park(elements[20]) && access.writes.count == 20)
            positioner.forget(CFHash(elements[0]))
            assert(positioner.park(elements[20]) && access.writes.count == 21)
        }
        // Given-up windows that have since closed make room for new ones; given-up
        // windows that are still open stay given up.
        do {
            let access = Access(); access.resetsAfterWrite = true
            let positioner = NativeBannerPositioner(access: access, budget: .fixed)
            let elements = (200..<221).map { access.window(Int32($0)) }
            for element in elements.prefix(20) {
                for _ in 0..<5 { assert(!positioner.park(element)) }
                assert(positioner.isExhausted(element))
            }
            access.resetsAfterWrite = false
            assert(!positioner.park(elements[20]))
            for element in elements.prefix(19) { access.positions[CFHash(element)] = nil }
            assert(positioner.park(elements[20]) && positioner.isExhausted(elements[19]))
            assert(!positioner.owns(elements[0]))
        }
        print("Native banner positioning: reset-loop limits, idle callback bounds, restoration, and lifetime checks passed")
    }
}
