import Foundation
import CoreWLAN
import Combine
import IslandCore
import ObjectiveC
import SystemConfiguration

protocol WirelessEventSource: AnyObject {
    func start(onChange: @escaping () -> Void) -> Bool
    func stop()
}

/// configd changes describe physical Wi-Fi interfaces without registering
/// CoreWLAN events, whose airportd reconnect path can spin after interruption.
final class SystemWirelessEventSource: WirelessEventSource {
    private final class Handler {
        let onChange: () -> Void
        init(_ onChange: @escaping () -> Void) { self.onChange = onChange }
    }
    private let queue = DispatchQueue(label: "com.dan.dynomite.wifi-events", qos: .utility)
    private var store: SCDynamicStore?

    static func notificationKeys(interfaceNames: [String]) -> [String] {
        Set(interfaceNames).sorted().flatMap { name in
            ["AirPort", "Link", "IPv4", "IPv6"].map { "State:/Network/Interface/\(name)/\($0)" }
        }
    }
    private static func physicalWiFiInterfaces() -> [String] {
        guard let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] else { return [] }
        return interfaces.compactMap { interface in
            guard SCNetworkInterfaceGetInterfaceType(interface) == kSCNetworkInterfaceTypeIEEE80211,
                  let name = SCNetworkInterfaceGetBSDName(interface) as String? else { return nil }
            return name
        }
    }
    func start(onChange: @escaping () -> Void) -> Bool {
        guard store == nil else { return true }
        let keys = Self.notificationKeys(interfaceNames: Self.physicalWiFiInterfaces())
        guard !keys.isEmpty else { return false }
        let handler = Handler(onChange)
        var context = SCDynamicStoreContext(version: 0,
            info: Unmanaged.passUnretained(handler).toOpaque(),
            retain: { pointer in
                _ = Unmanaged<Handler>.fromOpaque(pointer).retain()
                return pointer
            }, release: { pointer in
                Unmanaged<Handler>.fromOpaque(pointer).release()
            }, copyDescription: nil)
        guard let next = SCDynamicStoreCreate(nil, "Dynamite Wi-Fi changes" as CFString, { _, _, context in
            guard let context else { return }
            Unmanaged<Handler>.fromOpaque(context).takeUnretainedValue().onChange()
        }, &context),
              SCDynamicStoreSetNotificationKeys(next, keys as CFArray, nil),
              SCDynamicStoreSetDispatchQueue(next, queue) else { return false }
        store = next
        return true
    }
    func stop() {
        guard let store else { return }
        SCDynamicStoreSetDispatchQueue(store, nil)
        SCDynamicStoreSetNotificationKeys(store, nil, nil)
        self.store = nil
    }
    deinit { stop() }
}

/// Connection events only. No scanning, battery guesses, network names, or polling.
final class WirelessMonitor: NSObject, ObservableObject {
    private final class Activation {
        private let lock = NSLock()
        private var active = true
        func cancel() { lock.lock(); active = false; lock.unlock() }
        var isActive: Bool { lock.lock(); defer { lock.unlock() }; return active }
    }
    @Published private(set) var status = "Off"
    private(set) var currentConnection: WirelessConnection?
    var onConnect: ((Activity) -> Void)?
    private let queue = DispatchQueue(label: "com.dan.dynomite.hotspot", qos: .utility)
    // One read-only client for this monitor's lifetime. Never subscribe to its
    // events or recreate it on sleep, pause, or settings changes.
    private var client: CWWiFiClient?
    private let eventSource: any WirelessEventSource
    private let readConnection: (() -> WirelessConnection?)?
    private let debounceInterval: TimeInterval
    private var running = false
    private var activation: Activation?
    private var eventsAvailable = false
    private var generation = UUID()
    private var debounce: DispatchWorkItem?
    private var reading = false
    private var refreshPending = false
    private var transitions = HotspotTransitions()

    init(eventSource: any WirelessEventSource = SystemWirelessEventSource(),
         readConnection: (() -> WirelessConnection?)? = nil, debounceInterval: TimeInterval = 1) {
        self.eventSource = eventSource
        self.readConnection = readConnection
        self.debounceInterval = debounceInterval
        super.init()
    }
    func start() {
        guard !running else { return }
        running = true
        generation = UUID()
        let token = generation
        let activation = Activation()
        self.activation = activation
        transitions.reset()
        status = "Connecting…"
        queue.async { [weak self] in
            guard activation.isActive, let self else { return }
            let available = self.eventSource.start { [weak self] in self?.connectionChanged(token: token) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.running, self.generation == token else { return }
                self.eventsAvailable = available
                if available { self.refresh() }
                else { self.status = "Wi-Fi monitoring unavailable" }
            }
        }
    }
    func stop() {
        currentConnection = nil
        guard running else { return }
        running = false
        activation?.cancel(); activation = nil
        generation = UUID()
        debounce?.cancel(); debounce = nil
        refreshPending = false
        eventsAvailable = false
        transitions.reset()
        status = "Off"
        let source = eventSource
        queue.async { source.stop() }
    }
    func resetBaseline() {
        transitions.reset()
        refresh()
    }
    func refresh() {
        guard running else { return }
        guard !reading else { refreshPending = true; return }
        reading = true
        let token = generation
        let activation = self.activation
        queue.async { [weak self] in
            guard let self else { return }
            let connected: WirelessConnection?
            if activation?.isActive != true { connected = nil }
            else if let readConnection = self.readConnection { connected = readConnection() }
            else {
                if self.client == nil { self.client = CWWiFiClient.shared() }
                connected = self.client.flatMap { Self.connectionState(client: $0) }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.reading = false
                if self.running, self.generation == token {
                    let value = connected == .hotspot ? "Personal Hotspot connected" : connected == .wifi ? "Wi-Fi connected" : connected == .offline ? "Not connected" : "Unavailable on this macOS version"
                    self.currentConnection = connected
                    self.status = self.eventsAvailable ? value : value + " · monitoring unavailable"
                    if let activity = self.transitions.consume(connection: connected) { self.onConnect?(activity) }
                }
                if self.refreshPending {
                    self.refreshPending = false
                    self.refresh()
                }
            }
        }
    }
    private func connectionChanged(token: UUID) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.running, self.eventsAvailable, self.generation == token else { return }
            self.debounce?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.running, self.generation == token else { return }
                self.debounce = nil
                self.refresh()
            }
            self.debounce = work
            DispatchQueue.main.asyncAfter(deadline: .now() + self.debounceInterval, execute: work)
        }
    }

    /// Isolate the optional private read. All selectors and ABI return types are
    /// checked before calling; absent support yields nil, never a guessed result.
    static func connectionState(client: CWWiFiClient) -> WirelessConnection? {
        guard let interface = client.interface() else { return .offline }
        guard interface.powerOn() else { return .offline }
        guard let core = object(interface, selector: "corewifi"),
              let method = class_getInstanceMethod(type(of: core), NSSelectorFromString("currentScanResult")),
              method_getTypeEncoding(method)?.pointee == 64 else { return nil }
        guard let scan = object(core, selector: "currentScanResult") else { return .offline }
        let selector = NSSelectorFromString("isPersonalHotspot")
        guard let method = class_getInstanceMethod(type(of: scan), selector),
              method_getNumberOfArguments(method) == 2,
              method_getTypeEncoding(method)?.pointee == 66 else { return nil }
        typealias ReadBool = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(method_getImplementation(method), to: ReadBool.self)(scan, selector) ? .hotspot : .wifi
    }
    private static func object(_ source: NSObject, selector name: String) -> NSObject? {
        let selector = NSSelectorFromString(name)
        guard let method = class_getInstanceMethod(type(of: source), selector),
              method_getNumberOfArguments(method) == 2,
              method_getTypeEncoding(method)?.pointee == 64 else { return nil }
        return source.perform(selector)?.takeUnretainedValue() as? NSObject
    }
    deinit {
        activation?.cancel()
        debounce?.cancel()
        let source = eventSource
        queue.async { source.stop() }
    }
}
