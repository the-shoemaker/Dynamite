import AppKit
import IslandCore

private final class NotificationCount {
    private let lock = NSLock()
    private var value = 0
    func increment() { lock.lock(); value += 1; lock.unlock() }
    var count: Int { lock.lock(); defer { lock.unlock() }; return value }
}

private final class FakeKeyboard: KeyboardBacklightAccess {
    var value: Float? = 0.5
    var observer: (() -> Void)?
    var reads = 0
    var registrations = 0
    var writes = 0
    var supported = true
    func keyboards() -> [UInt64] { supported ? [42] : [] }
    func brightness(_ keyboard: UInt64) -> Float? { reads += 1; return value }
    func setBrightness(_ value: Float, keyboard: UInt64) -> Bool { writes += 1; self.value = value; return supported }
    func observe(_ keyboard: UInt64, changed: @escaping () -> Void) -> Bool { registrations += 1; observer = changed; return true }
    func stopObserving() { observer = nil }
}

@main struct VerifyKeyboardBacklight {
    static func main() throws {
        if CommandLine.arguments.contains("--raycast-hardware") {
            try verifyRaycastHardware()
            return
        }
        if CommandLine.arguments.contains("--hardware-roundtrip") {
            let access = SystemKeyboardBacklightAccess()
            guard let id = access.keyboards().first, let original = access.brightness(id) else { fatalError("No supported keyboard") }
            let notifications = NotificationCount()
            guard access.observe(id, changed: { notifications.increment() }) else { fatalError("No keyboard notification support") }
            defer { _ = access.setBrightness(original, keyboard: id); access.stopObserving() }
            let target = original > 0.9 ? original - 0.0625 : original + 0.0625
            guard access.setBrightness(target, keyboard: id) else { fatalError("Backlight write failed") }
            RunLoop.current.run(until: Date().addingTimeInterval(1))
            let observed = access.brightness(id)
            let notified = notifications.count
            precondition(access.setBrightness(original, keyboard: id), "Could not restore original brightness")
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            precondition(abs((access.brightness(id) ?? -1) - original) < 0.01, "Original brightness was not restored")
            precondition(abs((observed ?? -1) - target) < 0.01, "Hardware brightness did not reach the requested level")
            precondition(notified > 0, "Hardware changed without delivering a notification")
            print("PASS: real keyboard backlight write/readback and \(notified) change notifications; original brightness restored")
            return
        }
        if CommandLine.arguments.contains("--hardware") {
            let access = SystemKeyboardBacklightAccess()
            let ids = access.keyboards()
            print("Keyboard backlights: \(ids)")
            for id in ids {
                guard let value = access.brightness(id), value.isFinite, (0...1).contains(value) else { fatalError("Invalid hardware brightness") }
                print("Keyboard \(id): \(Int((value * 100).rounded()))%; notifications: \(access.observe(id) {})")
                access.stopObserving()
            }
            return
        }
        let queue = DispatchQueue(label: "keyboard-verification")
        let fake = FakeKeyboard()
        let controller = KeyboardBacklightController(access: fake, raycast: nil)
        var changes: [Int] = []
        queue.sync {
            controller.onChange = { changes.append($0.value) }
            controller.start(on: queue); controller.start(on: queue)
            precondition(fake.registrations == 1 && changes.isEmpty)
            fake.value = 0.75
            for _ in 0..<100 { fake.observer?() }
        }
        Thread.sleep(forTimeInterval: 0.1)
        queue.sync {
            precondition(changes == [75] && fake.reads == 2, "Notification burst must coalesce into one read")
            precondition(controller.adjust(.keyboardBrightnessUp, fine: false) && changes == [75, 81])
            precondition(!controller.adjust(.volumeUp, fine: false))
            fake.value = 1
            precondition(controller.adjust(.keyboardBrightnessUp, fine: false) && changes == [75, 81])
            fake.value = .nan
            let writes = fake.writes
            precondition(!controller.adjust(.keyboardBrightnessDown, fine: false) && fake.writes == writes)
            fake.value = 0.2
            let late = fake.observer
            fake.observer?()
            controller.stop()
            late?()
        }
        Thread.sleep(forTimeInterval: 0.1)
        queue.sync {
            precondition(changes == [75, 81] && fake.observer == nil, "Stopped observer must never deliver stale updates")
            fake.value = 0.4
            controller.start(on: queue)
            precondition(fake.registrations == 2 && changes == [75, 81])
            controller.stop()
            fake.supported = false
            controller.start(on: queue)
            precondition(!controller.adjust(.keyboardBrightnessDown, fine: false))
            controller.stop()
        }
        print("PASS: keyboard brightness baseline, coalescing, bounds, invalid hardware, restart and stale callback cleanup; no idle polling")
        try verifyRaycastSignals()
    }

    private static func verifyRaycastSignals() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let helper = dir.appendingPathComponent("keyboard")
        let fixture = dir.appendingPathComponent("reading.json")
        let marker = dir.appendingPathComponent("raycast-keyboard-brightness-dim-hold.json")
        try Data("""
        #!/bin/sh
        [ "$#" = 1 ] && [ "$1" = get ] || exit 1
        /bin/cat "${0%/*}/reading.json"
        """.utf8).write(to: helper)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)
        func writeReading(_ text: String) throws { try Data(text.utf8).write(to: fixture, options: .atomic) }
        try writeReading(#"{"brightness":0.1,"changed":false}"#)
        let queue = DispatchQueue(label: "raycast-signal-verification")
        let fake = FakeKeyboard()
        let controller = KeyboardBacklightController(access: fake, raycast: RaycastKeyboardBrightness(executable: helper, holdDirectory: dir))
        let workspace = NotificationCenter()
        let distributed = NotificationCenter()
        let lifecycle = KeyboardBacklightLifecycle(workspace: workspace, distributed: distributed, settlingTime: 0.25)
        var changes: [Double] = []
        queue.sync {
            controller.onChange = { changes.append($0.percentage) }
            controller.start(on: queue)
        }
        lifecycle.onAvailabilityChanged = {
            queue.sync {
                if lifecycle.allowsMonitoring { controller.start(on: queue) }
                else { controller.stop() }
            }
        }
        lifecycle.start()
        defer {
            lifecycle.onAvailabilityChanged = nil
            lifecycle.stop()
            queue.sync { controller.stop() }
        }
        func check(_ expected: [Double]) {
            Thread.sleep(forTimeInterval: 0.22)
            let actual = queue.sync { changes }
            precondition(actual.count == expected.count && zip(actual, expected).allSatisfy { abs($0 - $1) < 0.001 },
                         "Unexpected helper readout: \(actual)")
        }
        check([])
        try writeReading(#"{"brightness":0.025,"changed":false}"#)
        try Data("{\"pid\":\(getpid())}".utf8).write(to: marker, options: .atomic)
        check([2.5])
        try writeReading(#"{"brightness":0,"changed":false}"#)
        for _ in 0..<100 { queue.sync { fake.observer?() } }
        check([2.5]) // The PWM events must not read while a live hold stays steady.
        try FileManager.default.removeItem(at: marker)
        check([2.5, 0])
        queue.sync { fake.observer?() }
        check([2.5, 0])
        try writeReading(#"{"brightness":2,"changed":false}"#)
        queue.sync { fake.observer?() }
        check([2.5, 0])
        try writeReading(#"{"brightness":0.7,"changed":false}"#)
        queue.sync { fake.observer?() }
        check([2.5, 0, 70])
        print("PASS: helper baseline, hold with PWM, off once, duplicate and invalid reads, and normal brightness changes")

        let lateObserver = queue.sync { fake.observer }
        distributed.post(name: KeyboardBacklightLifecycle.screenLocked, object: nil)
        workspace.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        lifecycle.systemWillSleep()
        try writeReading(#"{"brightness":0,"changed":false}"#)
        lateObserver?()
        lifecycle.systemDidWake()
        workspace.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        precondition(!lifecycle.allowsMonitoring && queue.sync { fake.observer == nil }, "Wake must respect the lock")
        distributed.post(name: KeyboardBacklightLifecycle.screenUnlocked, object: nil)
        precondition(!lifecycle.allowsMonitoring, "Unlock must let the system restore the backlight before sampling")
        try writeReading(#"{"brightness":0.45,"changed":false}"#)
        lateObserver?()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        precondition(lifecycle.allowsMonitoring && queue.sync { fake.observer != nil })
        check([2.5, 0, 70])
        try writeReading(#"{"brightness":0.55,"changed":false}"#)
        queue.sync { fake.observer?() }
        check([2.5, 0, 70, 55])

        workspace.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        lifecycle.stop()
        RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        precondition(!lifecycle.allowsMonitoring && queue.sync { fake.observer == nil }, "Stop must cancel a pending wake restart")
        print("PASS: display wake waits for unlock, restoration seeds a silent baseline, and later adjustments appear")
    }

    private static func verifyRaycastHardware() throws {
        enum Failure: Error { case commandFailed([String]), unexpectedReadout([Double]) }
        let path = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/raycast/extensions/keyboard-brightness/assets/keyboard")
        func run(_ args: [String]) throws -> Double {
            let command = Process()
            let pipe = Pipe()
            command.executableURL = path
            command.arguments = args
            command.standardOutput = pipe
            try command.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            command.waitUntilExit()
            guard command.terminationStatus == 0,
                  let result = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let level = result["brightness"] as? Double else { throw Failure.commandFailed(args) }
            return level
        }
        let original = try run(["get"])
        var restored = false
        defer { if !restored { _ = try? run(["set", String(original)]) } }
        let controller = KeyboardBacklightController()
        let queue = DispatchQueue(label: "raycast-hardware-verification")
        var changes: [Double] = []
        _ = try run(["set", "0"])
        queue.sync {
            controller.onChange = { changes.append($0.percentage) }
            controller.start(on: queue)
        }
        defer { queue.sync { controller.stop() } }
        func check(_ expected: [Double], after seconds: Double = 0.3) throws {
            RunLoop.current.run(until: Date().addingTimeInterval(seconds))
            let actual = queue.sync { changes }
            guard actual.count == expected.count, zip(actual, expected).allSatisfy({ abs($0 - $1) < 0.001 }) else {
                throw Failure.unexpectedReadout(actual)
            }
        }
        try check([])
        _ = try run(["decrease"])
        try check([])
        _ = try run(["increase", "--fine"])
        try check([2.5], after: 3)
        _ = try run(["increase"])
        try check([2.5, 12.5])
        _ = try run(["increase"])
        try check([2.5, 12.5, 22.5])
        _ = try run(["set", "0"])
        try check([2.5, 12.5, 22.5, 0])
        _ = try run(["decrease", "--fine"])
        try check([2.5, 12.5, 22.5, 0])
        _ = try run(["set", "0.7"])
        try check([2.5, 12.5, 22.5, 0, 70])
        _ = try run(["set", "1"])
        try check([2.5, 12.5, 22.5, 0, 70, 100])
        _ = try run(["increase"])
        try check([2.5, 12.5, 22.5, 0, 70, 100])
        _ = try run(["set", String(original)])
        restored = abs(try run(["get"]) - original) < 0.00001
        precondition(restored, "Original keyboard brightness not restored")
        print("PASS: installed Raycast helper emitted 2.5%, 12.5%, 22.5%, 0%, 70%, and 100%; steady dim hold and endpoint presses stayed quiet; original level restored")
    }
}
