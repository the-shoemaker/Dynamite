import Foundation
import Combine
import Network
import IslandCore

protocol InternetProbing: AnyObject {
    func start(address: String, completion: @escaping (Bool) -> Void)
    func cancel()
}

/// One numeric-address ICMP echo, bounded to two seconds. Sent from an
/// unprivileged in-process ICMP datagram socket, so a probe costs one packet
/// instead of a process launch. Falls back to `/sbin/ping` if the socket is
/// unavailable. No name lookup, shell, or waiting on the UI thread.
final class InternetPing: InternetProbing {
    private let queue = DispatchQueue(label: "com.dan.dynomite.internet.ping", qos: .utility)
    private let timeout: TimeInterval
    private var process: Process?
    private var reader: DispatchSourceRead?
    private var deadline: DispatchSourceTimer?
    private var completion: ((Bool) -> Void)?
    private var sequence: UInt16 = 0
    private let identifier = UInt16(truncatingIfNeeded: getpid())
    /// Lifecycle checks can force the subprocess path.
    var allowsSocket = true

    init(timeout: TimeInterval = 2) { self.timeout = timeout }

    func start(address: String, completion: @escaping (Bool) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            self.teardown()
            if !(self.allowsSocket && self.startSocket(address: address, completion: completion)) {
                self.startProcess(address: address, completion: completion)
            }
        }
    }
    func cancel() {
        // Retain the probe until queued teardown finishes, including deinit.
        queue.async { self.teardown() }
    }

    private func startSocket(address: String, completion: @escaping (Bool) -> Void) -> Bool {
        var target = sockaddr_in()
        target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        target.sin_family = sa_family_t(AF_INET)
        guard inet_pton(AF_INET, address, &target.sin_addr) == 1 else { return false }
        let descriptor = socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP)
        guard descriptor >= 0 else { return false }
        _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
        var noSigPipe: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
        sequence &+= 1
        let sequence = self.sequence
        let packet = Self.echoRequest(identifier: identifier, sequence: sequence)
        self.completion = completion
        let reader = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
        reader.setEventHandler { [weak self] in
            guard let self else { return }
            if Self.receiveReply(descriptor, from: target.sin_addr, sequence: sequence) { self.finish(true) }
        }
        reader.setCancelHandler { close(descriptor) }
        self.reader = reader
        reader.resume()
        let sent = packet.withUnsafeBytes { bytes in
            withUnsafePointer(to: &target) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    sendto(descriptor, bytes.baseAddress, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        // No route or interface: a definite failed probe, not a missing capability.
        guard sent == packet.count else { finish(false); return true }
        let deadline = DispatchSource.makeTimerSource(queue: queue)
        deadline.schedule(deadline: .now() + timeout, leeway: .milliseconds(100))
        deadline.setEventHandler { [weak self] in self?.finish(false) }
        self.deadline = deadline
        deadline.resume()
        return true
    }
    private func startProcess(address: String, completion: @escaping (Bool) -> Void) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/sbin/ping")
        process.arguments = ["-n", "-c", "1", "-t", "2", "-W", "1000", address]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { process in
            DispatchQueue.main.async { completion(process.terminationStatus == 0) }
        }
        self.process = process
        do { try process.run() }
        catch { DispatchQueue.main.async { completion(false) } }
    }
    private func finish(_ reachable: Bool) {
        guard let completion else { return }
        self.completion = nil
        teardown()
        DispatchQueue.main.async { completion(reachable) }
    }
    /// Cancels without reporting; callers discard stale probes by generation.
    private func teardown() {
        completion = nil
        reader?.cancel(); reader = nil
        deadline?.cancel(); deadline = nil
        if process?.isRunning == true { process?.terminate() }
        process = nil
    }

    static func echoRequest(identifier: UInt16, sequence: UInt16) -> [UInt8] {
        var packet: [UInt8] = [8, 0, 0, 0, UInt8(identifier >> 8), UInt8(identifier & 0xff),
                               UInt8(sequence >> 8), UInt8(sequence & 0xff)]
        packet += Array("dynamite".utf8)
        let sum = checksum(packet)
        packet[2] = UInt8(sum >> 8); packet[3] = UInt8(sum & 0xff)
        return packet
    }
    static func checksum(_ bytes: [UInt8]) -> UInt16 {
        var sum: UInt32 = 0
        var index = 0
        while index + 1 < bytes.count { sum += UInt32(bytes[index]) << 8 | UInt32(bytes[index + 1]); index += 2 }
        if index < bytes.count { sum += UInt32(bytes[index]) << 8 }
        while sum >> 16 != 0 { sum = (sum & 0xffff) + (sum >> 16) }
        return ~UInt16(sum)
    }
    /// Drains the socket. Darwin delivers the IPv4 header on ICMP datagram
    /// sockets; accept only an echo reply from the target with our sequence.
    private static func receiveReply(_ descriptor: Int32, from address: in_addr, sequence: UInt16) -> Bool {
        var buffer = [UInt8](repeating: 0, count: 512)
        var matched = false
        while true {
            var source = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = buffer.withUnsafeMutableBytes { bytes in
                withUnsafeMutablePointer(to: &source) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        recvfrom(descriptor, bytes.baseAddress, bytes.count, 0, $0, &length)
                    }
                }
            }
            guard count > 0 else { return matched }
            guard source.sin_addr.s_addr == address.s_addr else { continue }
            var offset = 0
            if buffer[0] >> 4 == 4 { offset = Int(buffer[0] & 0x0f) * 4 }
            guard count >= offset + 8, buffer[offset] == 0 else { continue }
            if UInt16(buffer[offset + 6]) << 8 | UInt16(buffer[offset + 7]) == sequence { matched = true }
        }
    }
}

/// Network changes trigger immediate checks. A single leeway-enabled deadline
/// checks every 30 seconds online or 5 seconds offline, only with a usable route.
/// Each check is one in-process packet; probing pauses while displays sleep.
final class InternetMonitor: ObservableObject {
    @Published private(set) var state: InternetState = .checking
    @Published private(set) var status = "Off"
    var onChange: ((InternetState, Bool) -> Void)?
    private let pathQueue = DispatchQueue(label: "com.dan.dynomite.internet.path", qos: .utility)
    private let probe: InternetProbing
    private var monitor: NWPathMonitor?
    private var deadline: DispatchSourceTimer?
    private var connectivity = InternetConnectivity()
    private(set) var running = false
    private(set) var probing = false
    private var generation = UUID()
    private var probeGeneration = UUID()
    private var hasPath = false
    private var address = InternetProbeSettings.defaultAddress

    init(probe: InternetProbing = InternetPing()) { self.probe = probe }

    @discardableResult
    func start(address: String, observePath: Bool = true) -> Bool {
        guard let normalized = InternetProbeSettings.normalizedAddress(address) else { return false }
        if running && self.address == normalized { return false }
        stop()
        self.address = normalized
        running = true
        generation = UUID()
        connectivity.reset()
        state = .checking
        status = "Checking internet…"
        guard observePath else { return true } // Injected path events for lifecycle verification.
        let token = generation
        let monitor = NWPathMonitor()
        self.monitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            DispatchQueue.main.async {
                guard let self, self.running, self.generation == token else { return }
                self.pathChanged(available: available)
            }
        }
        monitor.start(queue: pathQueue)
        return true
    }
    func stop() {
        guard running || probing || monitor != nil || deadline != nil else { return }
        running = false
        generation = UUID()
        cancelProbe()
        monitor?.pathUpdateHandler = nil
        monitor?.cancel(); monitor = nil
        hasPath = false
        connectivity.reset()
        state = .checking
        status = "Off"
    }
    func pathChanged(available: Bool) {
        guard running else { return }
        let recovered = !hasPath && available
        hasPath = available
        cancelProbe()
        if recovered { check() }
        else if available { scheduleCheck(after: 0.35) }
        else { publish(connectivity.pathUnavailable()) }
    }
    func refresh() {
        guard running, hasPath, !probing else { return }
        deadline?.cancel(); deadline = nil
        check()
    }
    private func cancelProbe() {
        deadline?.cancel(); deadline = nil
        probeGeneration = UUID()
        let wasProbing = probing
        probing = false
        if wasProbing { probe.cancel() }
    }
    private func check() {
        guard running, hasPath, !probing else { return }
        probing = true
        let session = generation
        let token = UUID()
        probeGeneration = token
        probe.start(address: address) { [weak self] reachable in
            guard let self, self.running, self.probing, self.generation == session, self.probeGeneration == token else { return }
            self.probing = false
            self.publish(self.connectivity.consumeProbe(reachable: reachable))
            self.scheduleCheck(after: self.connectivity.nextProbeInterval)
        }
    }
    private func publish(_ announcement: InternetState?) {
        let changed = state != connectivity.state
        if changed { state = connectivity.state }
        let nextStatus = state == .online ? "Online" : state == .offline ? "Offline" : "Checking internet…"
        if status != nextStatus { status = nextStatus }
        if changed { onChange?(state, announcement != nil) }
    }
    private func scheduleCheck(after interval: TimeInterval) {
        guard running, hasPath else { return }
        deadline?.cancel()
        let session = generation
        let token = probeGeneration
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + interval, leeway: .milliseconds(300))
        timer.setEventHandler { [weak self] in
            guard let self, self.running, self.hasPath, self.generation == session, self.probeGeneration == token else { return }
            self.deadline?.cancel(); self.deadline = nil
            self.check()
        }
        deadline = timer
        timer.resume()
    }
    deinit { deadline?.cancel(); monitor?.cancel(); probe.cancel() }
}
