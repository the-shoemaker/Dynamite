import Darwin
import Foundation

/// CoreBrightness signals ordinary changes. The extension atomically writes its
/// hold marker for sub-minimum changes, where hardware notifications can be PWM.
/// Both signals request a fresh `get`; neither supplies the displayed value.
final class RaycastKeyboardBrightness {
    private let executable: URL
    private let holdFile: URL
    private var queue: DispatchQueue?
    private var changed: ((Double) -> Void)?
    private var directoryWatch: DispatchSourceFileSystemObject?
    private var marker: Marker?
    private var workerPID: Int32?
    private var pending: DispatchWorkItem?
    private var timeout: DispatchWorkItem?
    private var process: Process?
    private var needsRead = false
    private var generation = UUID()
    private var previous: Double?
    var currentLevel: Double? { previous } // Hardware queue.

    private struct Marker: Equatable {
        let inode: UInt64
        let seconds: Int
        let nanoseconds: Int
    }
    private struct Hold: Decodable { let pid: Int32 }
    private struct Reading: Decodable { let brightness: Double }

    /// Set for the installed helper: the file identity that passed verification.
    /// A changed file is re-verified before it runs again.
    private var verifiedStamp: RaycastHelperTrust.Stamp?

    /// Only a helper that passes `RaycastHelperTrust` is used.
    static func installed() -> RaycastKeyboardBrightness? {
        let url = RaycastHelperTrust.url
        guard RaycastHelperTrust.status(at: url) == .trusted, let stamp = RaycastHelperTrust.stamp(url) else { return nil }
        let helper = RaycastKeyboardBrightness(executable: url)
        helper.verifiedStamp = stamp
        return helper
    }
    private func executableStillTrusted() -> Bool {
        guard let verifiedStamp else { return true } // Injected helpers in lifecycle checks.
        let current = RaycastHelperTrust.stamp(executable)
        if current == verifiedStamp { return true }
        guard let current, RaycastHelperTrust.status(at: executable) == .trusted else { return false }
        self.verifiedStamp = current
        return true
    }

    init(executable: URL, holdDirectory: URL = FileManager.default.temporaryDirectory) {
        self.executable = executable
        holdFile = holdDirectory.appendingPathComponent("raycast-keyboard-brightness-dim-hold.json")
    }

    func start(on queue: DispatchQueue, changed: @escaping (Double) -> Void) {
        guard self.queue == nil else { return }
        self.queue = queue
        self.changed = changed
        let descriptor = open(holdFile.deletingLastPathComponent().path, O_EVTONLY)
        if descriptor >= 0 {
            let watch = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: queue)
            let token = generation
            watch.setEventHandler { [weak self] in
                guard let self, self.generation == token, self.refreshMarker() else { return }
                self.requestRead()
            }
            watch.setCancelHandler { close(descriptor) }
            directoryWatch = watch
            watch.resume()
        }
        _ = refreshMarker()
        read()
    }

    func nativeBrightnessChanged() {
        let markerChanged = refreshMarker()
        // While a hold is active, its file gives the logical adjustment events.
        // The worker's hardware fades alone do not warrant launching `get`.
        if !markerChanged, previous != nil, let workerPID, kill(workerPID, 0) == 0 { return }
        requestRead()
    }

    func stop() {
        generation = UUID()
        queue = nil
        changed = nil
        directoryWatch?.cancel(); directoryWatch = nil
        pending?.cancel(); pending = nil
        // The time limit stays armed: it ends a helper that ignores termination.
        timeout = nil
        if let process, process.isRunning { process.terminate() }
        needsRead = false
        previous = nil
        marker = nil
        workerPID = nil
    }

    private func refreshMarker() -> Bool {
        var info = stat()
        let next: Marker? = stat(holdFile.path, &info) == 0
            ? Marker(inode: info.st_ino, seconds: info.st_mtimespec.tv_sec, nanoseconds: info.st_mtimespec.tv_nsec)
            : nil
        guard next != marker else { return false }
        marker = next
        workerPID = nil
        if next != nil, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG), info.st_size <= 1024,
           let data = try? Data(contentsOf: holdFile), let hold = try? JSONDecoder().decode(Hold.self, from: data), hold.pid > 0 {
            workerPID = hold.pid
        }
        return true
    }

    private func requestRead() {
        guard let queue, pending == nil else { return }
        let token = generation
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.generation == token else { return }
            self.pending = nil
            self.read()
        }
        pending = work
        queue.asyncAfter(deadline: .now() + .milliseconds(35), execute: work)
    }

    private func read() {
        guard let queue else { return }
        guard process == nil else { needsRead = true; return }
        guard executableStillTrusted() else { return }
        let token = generation
        let command = Process()
        let output = Pipe()
        command.executableURL = executable
        command.arguments = ["get"]
        command.standardInput = FileHandle.nullDevice
        command.standardOutput = output
        command.standardError = FileHandle.nullDevice
        command.terminationHandler = { [weak self] command in
            let data = command.terminationStatus == 0 ? output.fileHandleForReading.readDataToEndOfFile() : nil
            queue.async { [weak self] in self?.complete(command, data: data, token: token) }
        }
        do { try command.run() }
        catch { return }
        process = command
        let limit = DispatchWorkItem { [weak command] in
            guard let command, command.isRunning else { return }
            command.terminate()
            // A helper that ignores termination would block every later reading.
            queue.asyncAfter(deadline: .now() + 1) { [weak command] in
                if let command, command.isRunning { kill(command.processIdentifier, SIGKILL) }
            }
        }
        timeout = limit
        queue.asyncAfter(deadline: .now() + .milliseconds(750), execute: limit)
    }

    private func complete(_ command: Process, data: Data?, token: UUID) {
        guard process === command else { return }
        process = nil
        timeout?.cancel(); timeout = nil
        if generation == token, let data, let reading = try? JSONDecoder().decode(Reading.self, from: data),
           (0...1).contains(reading.brightness) {
            let old = previous
            previous = reading.brightness
            // The first successful read sets a baseline, including after start or wake.
            if let old, old != reading.brightness { changed?(reading.brightness) }
        }
        if needsRead {
            needsRead = false
            requestRead()
        }
    }
}
