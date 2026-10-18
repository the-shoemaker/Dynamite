import Foundation
import IslandCore

private final class EventSource: WirelessEventSource {
    private let lock = NSLock()
    private var callbacks: [() -> Void] = []
    private var startCount = 0
    private var stopCount = 0
    private var activeCount = 0
    private var peakActive = 0
    var succeeds = true // Set before the monitor starts.
    func start(onChange: @escaping () -> Void) -> Bool {
        lock.lock(); defer { lock.unlock() }
        startCount += 1
        callbacks.append(onChange)
        if succeeds { activeCount += 1; peakActive = max(peakActive, activeCount) }
        return succeeds
    }
    func stop() {
        lock.lock(); defer { lock.unlock() }
        if activeCount > 0 { stopCount += 1; activeCount -= 1 }
    }
    var counts: (starts: Int, stops: Int, active: Int, peak: Int) {
        lock.lock(); defer { lock.unlock() }
        return (startCount, stopCount, activeCount, peakActive)
    }
    func callback(_ index: Int? = nil) -> () -> Void {
        lock.lock(); defer { lock.unlock() }
        return callbacks[index ?? (callbacks.count - 1)]
    }
}

private final class Reader {
    private let lock = NSLock()
    private var value: WirelessConnection? = .wifi
    private var count = 0
    private var active = 0
    private var peak = 0
    private var nextGate: DispatchSemaphore?
    func set(_ value: WirelessConnection?) { lock.lock(); self.value = value; lock.unlock() }
    func blockNext() -> DispatchSemaphore {
        let gate = DispatchSemaphore(value: 0)
        lock.lock(); nextGate = gate; lock.unlock()
        return gate
    }
    func read() -> WirelessConnection? {
        precondition(!Thread.isMainThread, "Wi-Fi reads must stay off the UI thread")
        lock.lock()
        count += 1; active += 1; peak = max(peak, active)
        let result = value, gate = nextGate
        nextGate = nil
        lock.unlock()
        if let gate { precondition(gate.wait(timeout: .now() + 5) == .success, "Blocked fixture read timed out") }
        lock.lock(); active -= 1; lock.unlock()
        return result
    }
    var counts: (total: Int, active: Int, peak: Int) {
        lock.lock(); defer { lock.unlock() }
        return (count, active, peak)
    }
}

@main
struct VerifyWirelessLifecycle {
    static func settle(_ seconds: TimeInterval = 0.15) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { RunLoop.current.run(until: min(end, Date().addingTimeInterval(0.005))) }
    }
    static func until(_ message: String, _ condition: () -> Bool) {
        let end = Date().addingTimeInterval(3)
        while !condition() && Date() < end { settle(0.005) }
        precondition(condition(), message)
    }
    static func main() {
        let keys = SystemWirelessEventSource.notificationKeys(interfaceNames: ["en0", "en0"])
        precondition(Set(keys) == Set([
            "State:/Network/Interface/en0/AirPort", "State:/Network/Interface/en0/Link",
            "State:/Network/Interface/en0/IPv4", "State:/Network/Interface/en0/IPv6"
        ]) && keys.count == 4, "Observe only exact physical Wi-Fi keys, once each")
        let source = EventSource(), reader = Reader()
        let monitor = WirelessMonitor(eventSource: source, readConnection: reader.read, debounceInterval: 0.04)
        var announcements: [Feature] = []
        monitor.onConnect = { activity in
            precondition(Thread.isMainThread, "Published connection events must reach the UI thread")
            announcements.append(activity.feature)
        }
        monitor.refresh(); monitor.resetBaseline(); settle()
        precondition(reader.counts.total == 0 && source.counts.starts == 0, "Disabled monitor did work")
        monitor.start()
        until("Initial Wi-Fi read did not publish") { monitor.status == "Wi-Fi connected" }
        precondition(announcements.isEmpty, "Initial connection must establish a quiet baseline")
        for _ in 0..<1000 { monitor.start() }
        settle()
        precondition(source.counts.starts == 1 && reader.counts.total == 1, "Duplicate starts registered or read again")
        let oldCallback = source.callback()
        let baselineReads = reader.counts.total
        for _ in 0..<1000 { oldCallback() }
        settle(0.2)
        precondition(reader.counts.total == baselineReads + 1, "One event burst must produce one settled read")
        precondition(announcements.isEmpty, "Duplicate connected events announced a connection")
        reader.set(.offline); oldCallback()
        until("Disconnect was not read") { monitor.status == "Not connected" }
        reader.set(.hotspot); oldCallback()
        until("Hotspot reconnect was not announced") { announcements == [.hotspot] }
        for _ in 0..<100 { oldCallback() }
        settle(0.15)
        precondition(announcements == [.hotspot], "Duplicate callbacks announced the reconnect again")

        // Stop after the callback has armed its debounce, but before it can fire.
        let beforeStop = reader.counts.total
        oldCallback(); settle(0.005); monitor.stop()
        until("Observer did not stop") { source.counts.active == 0 }
        oldCallback(); monitor.refresh(); settle(0.15)
        precondition(reader.counts.total == beforeStop && monitor.status == "Off", "Stopped deadline or callback read Wi-Fi")

        reader.set(.wifi); monitor.start()
        until("Restart did not establish a fresh baseline") { monitor.status == "Wi-Fi connected" }
        let afterRestart = reader.counts.total
        oldCallback(); settle(0.15)
        precondition(reader.counts.total == afterRestart, "Old-session callback affected a restarted monitor")
        precondition(announcements == [.hotspot], "Restart emitted a false connection")

        // An old read remains blocked while the caller stops and starts again.
        reader.set(.offline)
        let gate = reader.blockNext()
        monitor.refresh()
        until("Fixture read never began") { reader.counts.active == 1 }
        monitor.stop(); reader.set(.hotspot); monitor.start(); gate.signal()
        until("Fresh read lost behind an old read") { monitor.status == "Personal Hotspot connected" }
        precondition(announcements == [.hotspot], "An old-session read manufactured a reconnect")
        precondition(reader.counts.peak == 1 && source.counts.peak == 1, "Readers or observers overlapped")

        // No native work may accumulate while sleep/pause toggles rapidly.
        let churnGate = reader.blockNext()
        monitor.refresh()
        until("Churn fixture read never began") { reader.counts.active == 1 }
        let churnStart = source.counts.starts, churnReads = reader.counts.total
        for _ in 0..<1000 { monitor.stop(); monitor.start() }
        monitor.stop(); churnGate.signal()
        settle(0.35)
        precondition(monitor.status == "Off" && source.counts.active == 0, "Rapid lifecycle changes left an observer active")
        precondition(source.counts.starts - churnStart <= 1, "Stale starts queued a registration backlog")
        precondition(reader.counts.total == churnReads, "Stopped lifecycle backlog started extra reads")
        let quietReads = reader.counts.total
        settle(0.2)
        precondition(reader.counts.total == quietReads, "Stopped monitor left a periodic deadline")

        // Exercise real admissions and teardown as well as cancelled admissions.
        let completedStarts = source.counts.starts
        for _ in 0..<100 {
            monitor.start()
            until("A lifecycle cycle failed to start") { monitor.status == "Personal Hotspot connected" }
            monitor.stop()
            until("A lifecycle cycle failed to stop") { source.counts.active == 0 }
        }
        precondition(source.counts.starts == completedStarts + 100,
                     "Completed cycles did not each register exactly once")
        precondition(source.counts.starts == source.counts.stops && source.counts.peak == 1,
                     "Completed cycles leaked or overlapped observers")
        precondition(announcements == [.hotspot], "Lifecycle baselines announced false reconnects")

        // Registration failure must remain quiet until an explicit lifecycle retry.
        let failedSource = EventSource(), failedReader = Reader()
        failedSource.succeeds = false
        let failed = WirelessMonitor(eventSource: failedSource, readConnection: failedReader.read, debounceInterval: 0.04)
        failed.start()
        until("Registration failure was not reported") { failed.status.contains("unavailable") }
        let failedCallback = failedSource.callback()
        for _ in 0..<100 { failed.start(); failedCallback() }
        settle(0.2)
        precondition(failedSource.counts.starts == 1 && failedReader.counts.total == 0,
                     "Failed registration retried itself or admitted events")
        failed.stop(); settle()
        print("PASS: wireless quiet baseline, 1000 duplicate starts, burst coalescing, reconnect deduplication, stale events/read rejection, serialized reads, 1000 blocked and 100 completed lifecycle cycles, stop-before-debounce, idle silence, and registration-failure silence")
    }
}
