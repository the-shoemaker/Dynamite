import Foundation
import Combine
import IOBluetooth
import CoreAudio
import IslandCore

/// Observes paired connections and reads AirPods battery on connection or on demand. Never scans or pairs.
final class BluetoothMonitor: NSObject, ObservableObject {
    @Published private(set) var status = "Off"
    struct ConnectedDevice: Identifiable {
        let id: String
        let name: String
        let symbol: String
        let battery: AirPodsBattery.Reading?
    }
    @Published private(set) var devices: [ConnectedDevice] = []
    private var refreshingDevices = false
    private var devicesRefreshPending = false
    var onConnect: ((Activity) -> Void)?
    var onUpdate: ((Activity) -> Void)?
    var onAirPodsReady: (() -> Void)?
    var airPodsEnabled = false
    var showAirPodsCaseBattery = false
    var onLowBattery: ((Activity) -> Void)?
    /// Warning levels; nil turns that warning off.
    var earbudsLowThreshold: Int?
    var caseLowThreshold: Int?
    /// Off unless the AirPods low-battery activity is on. Then connected AirPods
    /// are re-read once a minute in-process (no system_profiler, no scanning).
    var lowBatteryWarnings = false { didSet { if oldValue != lowBatteryWarnings { updateLowBatteryPolling() } } }
    private var lowBatteryWatch = AirPodsLowBattery.Watch()
    private var lowBatteryTimer: Timer?
    private var lowBatteryReadPending = false
    private var notification: IOBluetoothUserNotification?
    private var disconnects: [String: IOBluetoothUserNotification] = [:]
    private var outputReadPending = false // Main thread.
    private var outputGeneration: UUID? // reads queue.
    private var lastOutputDevice: AudioDeviceID? // reads queue.
    private var outputListener: AudioObjectPropertyListenerBlock?
    private struct Announcement {
        let identifier: String
        let time: TimeInterval
        var caseLevel: Int?
        var triedCaseReport = false
    }
    private var lastAnnouncement: Announcement?
    private struct CaseReportRequest {
        let id = UUID()
        var callbacks: [(Int?) -> Void]
    }
    private var pendingCaseReports: [String: CaseReportRequest] = [:]
    /// `system_profiler` costs seconds of CPU across helper processes. A case
    /// level changes slowly, so reuse a report for two minutes (an unavailable
    /// report for 30 seconds) across reconnects and shortcut presses.
    private var caseReportCache: [String: (level: Int?, time: TimeInterval)] = [:]
    private var running = false
    private var generation = UUID()
    private let reads = DispatchQueue(label: "com.dan.dynomite.bluetooth", qos: .utility)
    private let caseReports = DispatchQueue(label: "com.dan.dynomite.bluetooth.case-report", qos: .utility)

    func start() {
        guard !running else { return }
        running = true
        generation = UUID()
        let token = generation
        reads.async { [weak self] in self?.lastOutputDevice = nil; self?.outputGeneration = token }
        startOutputListener()
        reads.async { [weak self] in
            let initial = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? [])
                .filter { $0.isConnected() }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.running, self.generation == token else { return }
                // Initial devices need disconnect listeners immediately. Waiting for
                // their first connect callback would suppress the first real reconnect.
                for device in initial {
                    guard let id = device.addressString else { continue }
                    self.disconnects[id] = device.register(forDisconnectNotification: self,
                        selector: #selector(self.disconnected(_:device:)))
                }
                self.notification = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(self.connected(_:device:)))
                if self.notification == nil { self.stop(); self.status = "Bluetooth monitoring unavailable" }
                else { self.status = "Watching paired devices" }
                self.refreshDevices()
            }
        }
    }
    func stop() {
        running = false
        if let outputListener {
            var property = Self.outputProperty
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &property, reads, outputListener)
        }
        outputListener = nil
        outputReadPending = false
        reads.async { [weak self] in self?.outputGeneration = nil; self?.lastOutputDevice = nil }
        lastAnnouncement = nil
        lowBatteryWatch.reset()
        // A read that is still running belongs to the old generation and never
        // reports back, so it must not block warnings after the next start.
        lowBatteryReadPending = false
        updateLowBatteryPolling()
        pendingCaseReports.removeAll()
        generation = UUID()
        notification?.unregister()
        notification = nil
        disconnects.values.forEach { $0.unregister() }
        disconnects.removeAll()
        status = "Off"
        devices = []
        refreshingDevices = false
        devicesRefreshPending = false
    }
    /// On-demand details for Settings, plus existing connection events. No scan
    /// or polling timer is added, and this never announces an activity.
    func refreshDevices() {
        guard running else { return }
        guard !refreshingDevices else { devicesRefreshPending = true; return }
        refreshingDevices = true
        let token = generation
        reads.async { [weak self] in
            let devices = Self.connectedDevices()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == token else { return }
                self.refreshingDevices = false
                guard self.running else { return }
                self.devices = devices.filter { self.disconnects[$0.id] != nil }
                if self.devicesRefreshPending {
                    self.devicesRefreshPending = false
                    self.refreshDevices()
                }
            }
        }
    }
    private static func connectedDevices() -> [ConnectedDevice] {
        (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? [])
            .filter { $0.isConnected() }.compactMap { device -> ConnectedDevice? in
                guard let id = device.addressString else { return nil }
                let battery = AirPodsBattery.read(device)
                let name = (device.name ?? "Bluetooth device").split(whereSeparator: { $0.isNewline }).joined(separator: " ")
                let symbol = battery?.symbol ?? (device.deviceClassMajor == 4 ? "headphones" : device.deviceClassMajor == 5 ? "keyboard" : Feature.bluetooth.symbol)
                return ConnectedDevice(id: id, name: name, symbol: symbol, battery: battery)
            }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    func readAirPodsActivity(_ completion: @escaping (Activity) -> Void) {
        guard running, airPodsEnabled else { return }
        let token = generation
        let observers = disconnects
        reads.async { [weak self] in
            guard let device = Self.connectedDevices().first(where: { observers[$0.id] != nil && $0.battery != nil }),
                  let reading = device.battery, let observer = observers[device.id] else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.running, self.airPodsEnabled, self.generation == token,
                      self.disconnects[device.id] === observer else { return }
                if self.showAirPodsCaseBattery && reading.needsCaseReport {
                    self.readCaseReport(for: device.id) { [weak self] level in
                        guard let self, self.airPodsEnabled, self.disconnects[device.id] === observer else { return }
                        completion(reading.fillingMissingCase(with: level).activity)
                    }
                } else { completion(reading.activity) }
            }
        }
    }
    @objc private func connected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.running, self.notification === notification else { return }
            let token = self.generation
            self.reads.async { [weak self] in
                guard device.isPaired(), device.isConnected(), let identifier = device.addressString else { return }
                let rawName = device.name ?? "Bluetooth"
                let name = rawName.split(whereSeparator: { $0.isNewline }).joined(separator: " ")
                let label = name.count > 18 ? String(name.prefix(17)) + "…" : name
                let major = device.deviceClassMajor
                let airPodsSymbol = AirPodsBattery.symbol(for: device)
                let symbol = major == 4 ? "headphones" : major == 5 ? "keyboard" : Feature.bluetooth.symbol
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.running, self.generation == token, self.disconnects[identifier] == nil else { return }
                    // Remove the identity on disconnection so a later reconnection can announce once.
                    guard let observer = device.register(forDisconnectNotification: self, selector: #selector(self.disconnected(_:device:))) else {
                        self.status = "Connection tracking unavailable"
                        return
                    }
                    self.disconnects[identifier] = observer
                    self.refreshDevices()
                    if self.airPodsEnabled {
                        if airPodsSymbol != nil { self.onAirPodsReady?() }
                        self.readBattery(device, identifier: identifier, label: label, fallbackSymbol: symbol,
                                         token: token, attempt: 0, deviceName: rawName, verifiedSymbol: airPodsSymbol)
                    } else {
                        self.onConnect?(BluetoothConnectionActivity.make(isAirPods: airPodsSymbol != nil,
                            airPodsEnabled: self.airPodsEnabled, label: label, symbol: symbol, batteryPercentage: nil))
                    }
                }
            }
        }
    }
    private func readBattery(_ device: IOBluetoothDevice, identifier: String, label: String,
                             fallbackSymbol: String, token: UUID, attempt: Int, deviceName: String, verifiedSymbol: String?) {
        let observer = disconnects[identifier]
        reads.asyncAfter(deadline: .now() + (attempt == 0 ? 0.25 : 0.8)) { [weak self] in
            guard device.isConnected() else { return }
            let reading = AirPodsBattery.read(device)
            let audioDevice = device.deviceClassMajor == 4
            DispatchQueue.main.async { [weak self] in
                guard let self, self.running, self.generation == token else { return }
                if let observer, self.disconnects[identifier] !== observer { return }
                if self.airPodsEnabled, let reading, let percent = reading.percentage {
                    self.announceAirPods(identifier: identifier, name: deviceName, reading: reading, percent: percent)
                } else if self.airPodsEnabled && (reading != nil || verifiedSymbol != nil || audioDevice) && attempt < 3 {
                    self.readBattery(device, identifier: identifier, label: label, fallbackSymbol: fallbackSymbol,
                                     token: token, attempt: attempt + 1, deviceName: deviceName, verifiedSymbol: reading?.symbol ?? verifiedSymbol)
                } else if self.airPodsEnabled, let symbol = reading?.symbol ?? verifiedSymbol {
                    // Missing battery data must not first play Bluetooth and then
                    // AirPods when the output route/battery eventually settles.
                    let unavailable = reading ?? AirPodsBattery.Reading(symbol: symbol, percentage: nil, left: nil, right: nil, caseLevel: nil)
                    self.announceAirPods(identifier: identifier, name: deviceName, reading: unavailable, percent: nil)
                } else {
                    self.onConnect?(BluetoothConnectionActivity.make(isAirPods: reading?.symbol != nil || verifiedSymbol != nil,
                        airPodsEnabled: self.airPodsEnabled, label: label, symbol: fallbackSymbol, batteryPercentage: nil))
                }
            }
        }
    }
    private static var outputProperty: AudioObjectPropertyAddress {
        .init(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal,
              mElement: kAudioObjectPropertyElementMain)
    }
    private func startOutputListener() {
        guard outputListener == nil else { return }
        let token = generation
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.running, self.generation == token, !self.outputReadPending else { return }
                self.outputReadPending = true
                self.reads.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    self?.outputChanged(token: token)
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.generation == token else { return }
                        self.outputReadPending = false
                    }
                }
            }
        }
        var property = Self.outputProperty
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &property, reads, listener) == noErr {
            outputListener = listener
        }
    }
    // Smart Routing can activate an already-connected AirPods link. CoreAudio's
    // event covers that case without polling or changing the selected output.
    private func outputChanged(token: UUID) {
        guard outputGeneration == token else { return }
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var property = Self.outputProperty
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &property, 0, nil, &size, &deviceID) == noErr else { return }
        guard lastOutputDevice != deviceID else { return }
        lastOutputDevice = deviceID
        guard deviceID != 0 else { return }
        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        property = .init(mSelector: kAudioDevicePropertyDeviceUID, mScope: kAudioObjectPropertyScopeGlobal,
                         mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(deviceID, &property, 0, nil, &size, &uid) == noErr, let uid else { return }
        let output = (uid.takeRetainedValue() as String).filter { $0.isLetter || $0.isNumber }.lowercased()
        let connected = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []).filter { $0.isConnected() }
        guard let device = connected.first(where: {
            guard let address = $0.addressString else { return false }
            return output.contains(address.filter { $0.isLetter || $0.isNumber }.lowercased())
        }), let identifier = device.addressString else { return }
        let name = device.name ?? "AirPods"
        guard let airPodsSymbol = AirPodsBattery.symbol(for: device) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.running, self.generation == token, self.airPodsEnabled else { return }
            self.onAirPodsReady?()
            self.readBattery(device, identifier: identifier, label: "AirPods", fallbackSymbol: "headphones",
                token: token, attempt: 0, deviceName: name, verifiedSymbol: airPodsSymbol)
        }
    }
    private func updateDevice(identifier: String, name: String, reading: AirPodsBattery.Reading) {
        let device = ConnectedDevice(id: identifier, name: name, symbol: reading.symbol, battery: reading)
        if let index = devices.firstIndex(where: { $0.id == identifier }) {
            devices[index] = device
        } else { devices.append(device) }
    }
    private func announceAirPods(identifier: String, name: String, reading: AirPodsBattery.Reading, percent: Int?) {
        let now = ProcessInfo.processInfo.systemUptime
        let duplicate = lastAnnouncement.map { $0.identifier == identifier && now - $0.time < 4 } ?? false
        if !duplicate {
            lastAnnouncement = Announcement(identifier: identifier, time: now, caseLevel: nil)
        }
        let reading = reading.fillingMissingCase(with: lastAnnouncement?.caseLevel)
        lastAnnouncement?.caseLevel = reading.caseLevel
        updateDevice(identifier: identifier, name: name, reading: reading)
        let activity = BluetoothConnectionActivity.make(isAirPods: true, airPodsEnabled: true,
            label: "AirPods", symbol: reading.symbol, batteryPercentage: percent, caseBatteryPercentage: reading.caseLevel)
        if duplicate { onUpdate?(activity) }
        else {
            status = "AirPods connected" + (percent.map { " · \($0)%" } ?? "")
            onConnect?(activity)
            onAirPodsReady?()
        }
        if reading.needsCaseReport { requestCaseReport() }
        // Connecting already low is shown in red on this activity; only later
        // drops while connected produce a warning.
        lowBatteryWatch.start(identifier, Self.levels(reading))
        updateLowBatteryPolling()
    }
    private static func levels(_ reading: AirPodsBattery.Reading) -> AirPodsLowBattery.Levels {
        AirPodsLowBattery.Levels(earbuds: reading.percentage, chargingCase: reading.caseLevel)
    }
    private func updateLowBatteryPolling() {
        let needed = running && airPodsEnabled && lowBatteryWarnings && !lowBatteryWatch.isEmpty
        if needed && lowBatteryTimer == nil {
            let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.checkLowBattery() }
            timer.tolerance = 15
            RunLoop.main.add(timer, forMode: .common)
            lowBatteryTimer = timer
        } else if !needed {
            lowBatteryTimer?.invalidate()
            lowBatteryTimer = nil
        }
    }
    private func checkLowBattery() {
        guard running, airPodsEnabled, lowBatteryWarnings, !lowBatteryReadPending else { return }
        // Without a disconnect listener nothing would ever end the polling.
        for id in lowBatteryWatch.devices where disconnects[id] == nil { lowBatteryWatch.forget(id) }
        guard !lowBatteryWatch.isEmpty else { updateLowBatteryPolling(); return }
        lowBatteryReadPending = true
        let token = generation
        let watched = Set(lowBatteryWatch.devices)
        reads.async { [weak self] in
            let readings = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []).compactMap { device -> (String, AirPodsBattery.Reading)? in
                guard let id = device.addressString, watched.contains(id), device.isConnected(),
                      let reading = AirPodsBattery.read(device) else { return nil }
                return (id, reading)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == token else { return }
                self.lowBatteryReadPending = false
                guard self.running, self.airPodsEnabled, self.lowBatteryWarnings else { return }
                for (id, reading) in readings where self.disconnects[id] != nil {
                    // Both at once is rare; the case warning then follows the earbuds one.
                    for (part, level) in self.lowBatteryWatch.consume(id, Self.levels(reading),
                            earbuds: self.earbudsLowThreshold, chargingCase: self.caseLowThreshold) {
                        self.onLowBattery?(AirPodsLowBattery.activity(part, level: level, symbol: reading.symbol))
                    }
                }
            }
        }
    }
    private func requestCaseReport() {
        guard showAirPodsCaseBattery, let announcement = lastAnnouncement, !announcement.triedCaseReport else { return }
        lastAnnouncement?.triedCaseReport = true
        let identifier = announcement.identifier
        readCaseReport(for: identifier) { [weak self] level in
            guard let self, let level, self.airPodsEnabled, self.showAirPodsCaseBattery,
                  let current = self.lastAnnouncement, current.identifier == identifier,
                  current.time == announcement.time, current.caseLevel == nil,
                  let device = self.devices.first(where: { $0.id == identifier }), let battery = device.battery else { return }
            self.lastAnnouncement?.caseLevel = level
            let reading = battery.fillingMissingCase(with: level)
            self.updateDevice(identifier: identifier, name: device.name, reading: reading)
            self.onUpdate?(reading.activity)
        }
    }
    private func readCaseReport(for identifier: String, completion: @escaping (Int?) -> Void) {
        let now = ProcessInfo.processInfo.systemUptime
        if let cached = caseReportCache[identifier], now - cached.time < (cached.level == nil ? 30 : 120) {
            completion(cached.level)
            return
        }
        if pendingCaseReports[identifier] != nil {
            pendingCaseReports[identifier]?.callbacks.append(completion)
            return
        }
        let request = CaseReportRequest(callbacks: [completion])
        pendingCaseReports[identifier] = request
        let token = generation
        caseReports.async { [weak self, requestID = request.id] in
            let level = AirPodsBattery.readReportedCase(for: identifier)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.running, self.generation == token,
                      self.pendingCaseReports[identifier]?.id == requestID else { return }
                self.caseReportCache[identifier] = (level, ProcessInfo.processInfo.systemUptime)
                self.pendingCaseReports.removeValue(forKey: identifier)?.callbacks.forEach { $0(level) }
            }
        }
    }
    @objc private func disconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        DispatchQueue.main.async { [weak self] in
            guard let identifier = device.addressString, self?.disconnects[identifier] === notification else { return }
            self?.disconnects.removeValue(forKey: identifier)?.unregister()
            self?.devices.removeAll { $0.id == identifier }
            self?.pendingCaseReports.removeValue(forKey: identifier)
            if self?.lastAnnouncement?.identifier == identifier { self?.lastAnnouncement = nil }
            self?.lowBatteryWatch.forget(identifier)
            self?.updateLowBatteryPolling()
        }
    }
}
