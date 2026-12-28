import AppKit
import Combine
import IslandCore
import MacAppUpdates

final class AppModel: ObservableObject {
    let settings = SettingsStore()
    let mediaKeys = MediaKeyMonitor()
    let hotKeys = ActivityHotKeys()
    let island = IslandCoordinator()
    let updater = NativeUpdater()
    let diagnostic = PerformanceDiagnostic()
    let wireless = WirelessMonitor()
    let internet = InternetMonitor()
    private var connectionAnnouncements = ConnectionAnnouncements()
    private var onlineAnnouncement: DispatchWorkItem?
    private var previousOfflinePersistence = false
    let bluetooth = BluetoothMonitor()
    let microphone = MicrophoneMonitor()
    let clock = ClockMonitor()
    let nativeNotifications = NativeActivityNotifications()
    let focus = FocusMonitor()
    let airDrop = AirDropMonitor()
    private var airDropActivity: Activity?
    private var clockActivity: Activity?
    private var timerVisibility = TimerVisibility()
    private var finishHandoff = TimerFinishHandoff()
    private var finishHandoffWork: DispatchWorkItem?
    private var finishHandoffDeadline: TimeInterval?
    private var hadClockAlert = false
    private var pausedTimerWork: DispatchWorkItem?
    private var pausedTimerDeadline: TimeInterval?
    private let hardwareQueue = DispatchQueue(label: "com.dan.dynomite.hardware", qos: .userInitiated)
    private let audio = AudioController()
    private let brightness = BrightnessController()
    private let keyboardBacklight = KeyboardBacklightController()
    /// Main-thread copy; the controller's helper changes on the hardware queue.
    private lazy var keyboardUsesRaycast = keyboardBacklight.usesRaycast
    @Published private(set) var raycastHelperStatus = RaycastHelperTrust.Status.absent
    private let keyboardBacklightLifecycle = KeyboardBacklightLifecycle()
    private let dateTimeAlerts = DateTimeAlerts()
    private var screensAwake = true
    private var shortcutRequest = UUID()
    private let shades = DisplayShadeController()
    private let battery = BatteryMonitor()
    private let capsLock = CapsLockMonitor()
    private var schedule = ActivitySchedule()
    private var capsLockActive = false
    private var capsLockRunning = false
    private var transitions = BatteryTransitions()
    private var subscriptions = Set<AnyCancellable>()
    private var observations: [NSObjectProtocol] = []
    private var batteryRunning = false
    private var sleeping = false
    private var acceptsShadeUpdates = false
    private var displayIDs: [UInt32] = []
    private var previousPlacement: DisplayPlacement?
    @Published private(set) var hasInternalBattery = BatteryMonitor.hasInternalBattery() ?? true
    @Published private(set) var batteryPercent: Int?

    func start() {
        hotKeys.onPress = { [weak self] in self?.revealActivity($0) }
        dateTimeAlerts.onShow = { [weak self] in self?.show(Activity(dateTime: Date())) }
        displayIDs = NSScreen.screens.compactMap { $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32 }
        brightness.onSoftwareBrightness = { [weak self] id, value in
            DispatchQueue.main.async {
                guard let self, self.acceptsShadeUpdates else { return }
                self.shades.set(value, displayID: id)
            }
        }
        bluetooth.onConnect = { [weak self] activity in
            self?.show(activity)

        }
        bluetooth.onAirPodsReady = { [weak self] in self?.nativeNotifications.airPodsConnected() }
        bluetooth.onUpdate = { [weak self] activity in self?.island.updateVisibleActivity(activity) }
        bluetooth.onLowBattery = { [weak self] activity in self?.show(activity) }
        wireless.onConnect = { [weak self] activity in self?.wirelessConnected(activity) }
        internet.onChange = { [weak self] state, announce in self?.internetChanged(state, announce: announce) }
        microphone.onChange = { [weak self] activity in self?.show(activity) }
        keyboardBacklight.onChange = { [weak self] activity in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.keyboardBacklightLifecycle.allowsMonitoring else { return }
                self.show(activity)
            }
        }
        keyboardBacklightLifecycle.onAvailabilityChanged = { [weak self] in
            guard let self else { return }
            if !self.keyboardBacklightLifecycle.allowsMonitoring,
               self.island.currentActivity?.feature == .keyboardBrightness {
                self.removeActivity(.keyboardBrightness)
            }
            self.updateKeyboardMonitoring(self.settings.preferences)
            self.configureMediaKeys(self.settings.preferences)
        }
        keyboardBacklightLifecycle.start()
        brightness.onSettled = { [weak self] activity in
            DispatchQueue.main.async { self?.island.updateVisibleActivity(activity) }
        }
        island.airDrop = airDrop
        island.clock = clock
        island.nativeNotifications = nativeNotifications
        nativeNotifications.onClockChange = { [weak self] in self?.updateCapsLock() }
        island.onClockHoverChanged = { [weak self] in self?.updateCapsLock() }
        airDrop.onChange = { [weak self] transfer in
            guard let self else { return }
            self.nativeNotifications.receivedFiles(transfer?.urls ?? [])
            self.airDropActivity = transfer.map { _ in Activity(.airDrop, value: 100, label: String(localized: "Received")) }
            self.updateCapsLock()
        }
        focus.onChange = { [weak self] activity in
            self?.nativeNotifications.focusChanged()
            self?.show(activity)
        }
        focus.onAvailability = { [weak self] in self?.nativeNotifications.focusAvailability($0) }
        audio.onAvailability = { [weak self] available in
            DispatchQueue.main.async { [weak self] in self?.nativeNotifications.volumeAvailability(available) }
        }
        audio.onChange = { [weak self] activity in
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.settings.preferences.paused,
                      self.settings.preferences.preference(for: .volume).enabled else { return }
                self.nativeNotifications.volumeChanged()
                self.show(activity)
            }
        }
        clock.onChange = { [weak self] reading in
            guard let self else { return }
            self.clockActivity = reading.map { Activity(.clockTimer, value: 0, label: String(localized: "Timer"),
                symbol: $0.paused ? "play.fill" : "pause.fill", isActive: !$0.paused, remainingSeconds: $0.remaining, totalDurationSeconds: $0.duration) }
            self.updateCapsLock()
        }
        island.onTemporaryExpired = { [weak self] in self?.temporaryExpired() }
        capsLock.onChange = { [weak self] active in
            guard let self else { return }
            self.capsLockActive = active
            if !active { self.removeActivity(.capsLock) }
            self.updateCapsLock()
        }
        capsLock.onUserToggle = { [weak self] active in
            guard let self, active, self.schedule.persistents.contains(where: { $0.feature != .capsLock }) else { return }
            self.show(.preview(.capsLock))
        }
        mediaKeys.handle = { [weak self] key, fine, completion in
            guard let self else { completion(false); return }
            let preferences = self.settings.preferences
            guard !preferences.paused, preferences.preference(for: key.feature).enabled else { completion(false); return }
            if key.feature == .keyboardBrightness && !self.keyboardBacklightLifecycle.allowsMonitoring {
                completion(false)
                return
            }
            let screen = IslandController.pointerScreen()
            let displayID = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32
            let showVividBoost = key.feature == .brightness && preferences.vividCompatibility &&
                screen.map(VividBridge.supports) == true
            self.hardwareQueue.async { [weak self] in
                guard let self else { completion(false); return }
                if key.feature == .keyboardBrightness {
                    completion(self.keyboardBacklight.adjust(key, fine: fine))
                    return
                }
                let activity: Activity?
                switch key.feature {
                case .volume: activity = self.audio.adjust(key, fine: fine)
                default: activity = self.brightness.adjust(key, fine: fine, displayID: displayID, vivid: showVividBoost,
                                           smooth: preferences.smoothBrightness, queue: self.hardwareQueue)
                }
                completion(activity != nil)
                if let activity {
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        if activity.feature == .volume { self.nativeNotifications.volumeChanged() }
                        self.show(activity)
                    }
                }
            }
        }
        battery.onChange = { [weak self] snapshot in
            guard let self else { return }
            if self.batteryPercent != snapshot.percent { self.batteryPercent = snapshot.percent }
            let activities = self.transitions.consume(snapshot, preferences: self.settings.preferences)
            // A target/low warning takes precedence over a simultaneous connection message.
            if let activity = activities.last {
                self.show(activity)
                if activity.feature == .lowBattery { self.nativeNotifications.lowBatteryShown() }
            }
        }
        settings.$preferences.map { ActivityAppearance($0) }.removeDuplicates()
            .sink { [weak self] in
                self?.bluetooth.showAirPodsCaseBattery = $0.showAirPodsCaseBattery
                self?.bluetooth.earbudsLowThreshold = $0.airPodsLowThreshold
                self?.bluetooth.caseLowThreshold = $0.airPodsCaseLowThreshold
                self?.island.configureAppearance($0)
            }.store(in: &subscriptions)
        settings.$preferences.removeDuplicates(by: { old, new in
            old.paused == new.paused && old.placement == new.placement &&
            old.keepOfflineVisible == new.keepOfflineVisible && old.internetProbeAddress == new.internetProbeAddress &&
            Feature.allCases.allSatisfy { old.preference(for: $0).enabled == new.preference(for: $0).enabled }
        }).dropFirst().sink { [weak self] preferences in
            // @Published emits before assignment. Reconcile after the store has changed.
            DispatchQueue.main.async { self?.reconcile(preferences) }
        }.store(in: &subscriptions)
        settings.$preferences.removeDuplicates(by: { old, new in
            old.activityShortcuts == new.activityShortcuts && old.dateTimeSchedule == new.dateTimeSchedule &&
                old.dateTimeIntervalMinutes == new.dateTimeIntervalMinutes
        }).dropFirst().sink { [weak self] preferences in
            self?.configureActivityTriggers(preferences)
        }.store(in: &subscriptions)
        settings.$preferences.map { preferences in
            Feature.allCases.map { preferences.preference(for: $0).duration }
        }.removeDuplicates().dropFirst().debounce(for: .milliseconds(120), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.restartChangedDuration() }.store(in: &subscriptions)
        observations.append(NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
            object: nil, queue: .main) { [weak self] _ in self?.reconcile(self?.settings.preferences ?? Preferences()) })
        observations.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { [weak self] _ in
                let ids = NSScreen.screens.compactMap { $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32 }
                if self?.displayIDs != ids {
                    self?.displayIDs = ids
                    self?.shades.clear()
                    self?.hardwareQueue.async { [weak self] in self?.brightness.displaysChanged() }
                }
                self?.island.screenParametersChanged()
                self?.updateCapsLock()
            })
        observations.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification,
            object: nil, queue: .main) { [weak self] _ in
                self?.sleeping = true
                if let self { self.configureActivityTriggers(self.settings.preferences) }
                self?.acceptsShadeUpdates = false
                self?.shades.clear()
                self?.schedule.reset()
                self?.island.hide(immediately: true)
                self?.keyboardBacklightLifecycle.systemWillSleep()
                self?.wireless.stop()
                self?.internet.stop()
                self?.onlineAnnouncement?.cancel(); self?.onlineAnnouncement = nil
                self?.connectionAnnouncements.reset()
                self?.bluetooth.stop()
                self?.microphone.stop()
                self?.clock.stop()
                self?.nativeNotifications.configure([])
                self?.focus.stop()
                self?.airDrop.stop()
                self?.airDropActivity = nil
                self?.hardwareQueue.async { [weak self] in self?.brightness.cancelRamps(); self?.audio.stopMonitoring() }
            })
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification] {
            observations.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                self.screensAwake = name == NSWorkspace.screensDidWakeNotification
                // Reconcile also pauses the internet probe while displays sleep
                // and checks immediately when they wake.
                self.reconcile(self.settings.preferences)
            })
        }
        for name in [Notification.Name.NSSystemTimeZoneDidChange, .NSSystemClockDidChange] {
            observations.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.dateTimeAlerts.reschedule()
            })
        }
        observations.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
            object: nil, queue: .main) { [weak self] _ in
                self?.sleeping = false
                self?.keyboardBacklightLifecycle.systemDidWake()
                self?.transitions.reset(to: nil)
                self?.battery.read()
                self?.capsLock.refresh()
                self?.wireless.resetBaseline()
                self?.reconcile(self?.settings.preferences ?? Preferences())
            })
        raycastHelperStatus = RaycastHelperTrust.status()
        _ = keyboardUsesRaycast // Capture before the hardware queue can replace the helper.
        reconcile(settings.preferences)
    }
    /// Re-checks the Raycast keyboard helper; `trust` pins the current file
    /// after the user reviewed a changed helper in Settings.
    func refreshRaycastHelper(trust: Bool = false) {
        if trust { RaycastHelperTrust.trustCurrent() }
        let status = RaycastHelperTrust.status()
        raycastHelperStatus = status
        guard (status == .trusted) != keyboardUsesRaycast else { return }
        hardwareQueue.async { [weak self] in
            guard let self else { return }
            self.keyboardBacklight.replaceRaycast(status == .trusted ? .installed() : nil)
            let uses = self.keyboardBacklight.usesRaycast
            DispatchQueue.main.async {
                self.keyboardUsesRaycast = uses
                self.configureMediaKeys(self.settings.preferences)
            }
        }
    }
    func refreshConnections() {
        refreshRaycastHelper()
        reconcile(settings.preferences)
        wireless.refresh()
        internet.refresh()
        clock.refresh()
        if settings.preferences.preference(for: .focus).enabled && !settings.preferences.paused { focus.refresh() }
    }
    private func reconcile(_ preferences: Preferences) {
        configureActivityTriggers(preferences)
        let watchInternet = !sleeping && screensAwake && !preferences.paused &&
            [.internetOffline, .internetOnline].contains { preferences.preference(for: $0).enabled }
        if watchInternet {
            if internet.start(address: preferences.internetProbeAddress) {
                removeActivity(.internetOffline); removeActivity(.internetOnline)
                onlineAnnouncement?.cancel(); onlineAnnouncement = nil
            }
        }
        else {
            internet.stop()
            onlineAnnouncement?.cancel(); onlineAnnouncement = nil
            connectionAnnouncements.reset()
            removeActivity(.internetOffline); removeActivity(.internetOnline)
        }
        if !sleeping && !preferences.paused && preferences.preference(for: .microphoneMute).enabled { microphone.start() }
        else { microphone.stop() }
        nativeNotifications.configure(Set([Feature.clockTimer, .airDrop, .airPods, .focus, .volume, .lowBattery].filter {
            !sleeping && !preferences.paused && preferences.preference(for: $0).enabled
        }))
        let watchVolume = !sleeping && !preferences.paused && preferences.preference(for: .volume).enabled
        hardwareQueue.async { [weak self] in
            guard let self else { return }
            if watchVolume { self.audio.startMonitoring(on: self.hardwareQueue) }
            else { self.audio.stopMonitoring() }
        }
        updateKeyboardMonitoring(preferences)
        if !sleeping && !preferences.paused && preferences.preference(for: .airDrop).enabled {
            // From here on, macOS has asked about Downloads, and looking there again brings up no question.
            UserDefaults.standard.set(true, forKey: "setup.downloadsCheckRequested")
            airDrop.start()
        }
        else { airDrop.stop(); airDropActivity = nil }
        if !sleeping && !preferences.paused && preferences.preference(for: .clockTimer).enabled { clock.start() }
        else { clock.stop(); clockActivity = nil }
        if !sleeping && !preferences.paused && preferences.preference(for: .focus).enabled { focus.start() }
        else { focus.stop() }
        acceptsShadeUpdates = !sleeping && !preferences.paused && preferences.preference(for: .brightness).enabled
        if !sleeping && !preferences.paused && (preferences.preference(for: .hotspot).enabled || preferences.preference(for: .wifi).enabled) { wireless.start() }
        else { wireless.stop() }
        bluetooth.airPodsEnabled = preferences.preference(for: .airPods).enabled
        bluetooth.lowBatteryWarnings = bluetooth.airPodsEnabled &&
            [.airPodsLowBattery, .airPodsCaseLowBattery].contains { preferences.preference(for: $0).enabled }
        if !sleeping && !preferences.paused && (preferences.preference(for: .bluetooth).enabled || bluetooth.airPodsEnabled) { bluetooth.start() }
        else { bluetooth.stop() }
        if preferences.paused || !preferences.preference(for: .brightness).enabled {
            shades.clear()
            hardwareQueue.async { [weak self] in self?.brightness.cancelRamps() }
        }
        configureMediaKeys(preferences)
        let needsBattery = !preferences.paused && [Feature.charging, .powerDisconnected, .chargeTarget, .lowBattery, .lowPowerMode].contains {
            preferences.preference(for: $0).enabled
        }
        if needsBattery && !batteryRunning {
            transitions.reset(to: nil)
            batteryRunning = true
            battery.start()
        } else if !needsBattery && batteryRunning {
            battery.stop()
            batteryRunning = false
            transitions.reset(to: nil)
        }
        for feature in Feature.allCases where !preferences.preference(for: feature).enabled { removeActivity(feature) }
        if preferences.paused || (previousPlacement != nil && previousPlacement != preferences.placement) {
            island.hide(immediately: true)
            schedule.reset()
        }
        previousPlacement = preferences.placement
        if previousOfflinePersistence != preferences.keepOfflineVisible {
            removeActivity(.internetOffline)
            if !preferences.keepOfflineVisible && internet.state == .offline { show(.preview(.internetOffline)) }
        }
        previousOfflinePersistence = preferences.keepOfflineVisible
        let needsCapsLock = !preferences.paused && preferences.preference(for: .capsLock).enabled
        if needsCapsLock {
            capsLockRunning = true
            capsLock.start()
        } else if capsLockRunning {
            capsLock.stop()
            capsLockRunning = false
        }
        updateCapsLock()
    }
    private func shouldMonitorKeyboard(_ preferences: Preferences) -> Bool {
        !sleeping && keyboardBacklightLifecycle.allowsMonitoring && !preferences.paused &&
            preferences.preference(for: .keyboardBrightness).enabled
    }
    private func configureActivityTriggers(_ preferences: Preferences) {
        let active = !sleeping && !preferences.paused
        let features = ActivitySettingsGroup.available(hasInternalBattery: hasInternalBattery).flatMap(\.features)
        var bindings: [Feature: ActivityShortcut] = [:]
        if active {
            for feature in features where preferences.preference(for: feature).enabled {
                bindings[feature] = preferences.activityShortcuts[feature.rawValue]
            }
        }
        hotKeys.configure(bindings)
        let schedule = active && screensAwake && preferences.preference(for: .dateTime).enabled
            ? preferences.dateTimeSchedule : .off
        dateTimeAlerts.configure(schedule: schedule, minutes: preferences.dateTimeIntervalMinutes)
    }

    private func revealActivity(_ feature: Feature) {
        let preferences = settings.preferences
        guard !sleeping, !preferences.paused, preferences.preference(for: feature).enabled,
              let shortcut = preferences.activityShortcuts[feature.rawValue] else { return }
        let request = UUID()
        shortcutRequest = request
        if [.airPods, .airPodsLowBattery, .airPodsCaseLowBattery].contains(feature) {
            bluetooth.readAirPodsActivity { [weak self] activity in
                guard let self, self.shortcutRequest == request else { return }
                if feature == .airPods { self.show(activity, durationOverride: shortcut.durationOverride); return }
                // Like the Mac low-battery shortcut: only when something is low.
                let preferences = self.settings.preferences
                let part: (AirPodsLowBattery.Part, Int)? = feature == .airPodsLowBattery ?
                    (activity.showsPercentage && activity.value <= preferences.airPodsLowThreshold ? (.earbuds, activity.value) : nil) :
                    activity.caseBatteryPercentage.flatMap { $0 <= preferences.airPodsCaseLowThreshold ? (.chargingCase, $0) : nil }
                if let (part, level) = part {
                    self.show(AirPodsLowBattery.activity(part, level: level, symbol: activity.symbol), durationOverride: shortcut.durationOverride)
                }
            }
        } else if [.brightness, .volume, .keyboardBrightness, .battery, .charging, .powerDisconnected, .chargeTarget, .lowBattery, .lowPowerMode].contains(feature) {
            let screen = preferences.placement == .main ? NSScreen.main : IslandController.pointerScreen()
            let id = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32
            let vivid = preferences.vividCompatibility && screen.map(VividBridge.supports) == true
            hardwareQueue.async { [weak self] in
                guard let self else { return }
                let activity: Activity?
                switch feature {
                case .volume: activity = self.audio.currentActivity()
                case .brightness: activity = id.flatMap { self.brightness.snapshot(displayID: $0, vivid: vivid) }
                case .keyboardBrightness: activity = self.keyboardBacklight.currentActivity()
                default: activity = BatteryMonitor.snapshot().flatMap { Self.batteryShortcut(feature, snapshot: $0, preferences: preferences) }
                }
                if let activity {
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.shortcutRequest == request else { return }
                        self.show(activity, durationOverride: shortcut.durationOverride)
                    }
                }
            }
        } else if let activity = currentShortcutActivity(feature) {
            show(activity, durationOverride: shortcut.durationOverride)
        }
    }

    private static func batteryShortcut(_ feature: Feature, snapshot: BatterySnapshot, preferences: Preferences) -> Activity? {
        let percent = snapshot.percent
        switch feature {
        case .battery:
            return Activity(.battery, value: percent, symbol: snapshot.charging ? Feature.charging.symbol : nil)
        case .charging where snapshot.pluggedIn:
            return Activity(.charging, value: percent, label: snapshot.charging ? String(localized: "Charging") : String(localized: "Power connected"))
        case .powerDisconnected where !snapshot.pluggedIn:
            return Activity(.powerDisconnected, value: percent, label: String(localized: "On battery"))
        case .chargeTarget where percent >= preferences.chargeTarget:
            return Activity(.chargeTarget, value: percent, label: percent == 100 ? String(localized: "Fully charged") : String(localized: "Target reached"))
        case .lowBattery where percent <= preferences.lowThreshold:
            return Activity(.lowBattery, value: percent, label: String(localized: "Battery low"))
        case .lowPowerMode:
            return Activity(.lowPowerMode, value: percent, label: snapshot.lowPowerMode ? String(localized: "Low Power Mode") : String(localized: "Low Power Mode off"), isActive: snapshot.lowPowerMode)
        default: return nil
        }
    }

    private func currentShortcutActivity(_ feature: Feature) -> Activity? {
        switch feature {
        case .dateTime: return Activity(dateTime: Date())
        case .capsLock: return Activity(.capsLock, value: 0, isActive: capsLockActive)
        case .microphoneMute:
            return microphone.isMuted.map { Activity(.microphoneMute, value: 0, label: String(localized: "Microphone"),
                symbol: $0 ? "mic.slash.fill" : "mic.fill", isActive: !$0) }
        case .focus: return focus.currentActivity()
        case .clockTimer: return clockActivity
        case .airDrop: return airDropActivity
        case .wifi where wireless.currentConnection == .wifi: return Activity(.wifi, value: 0, label: String(localized: "Wi-Fi"))
        case .hotspot where wireless.currentConnection == .hotspot: return Activity(.hotspot, value: 0, label: String(localized: "Hotspot"))
        case .internetOffline where internet.state == .offline: return Activity(.internetOffline, value: 0, label: String(localized: "Internet"))
        case .internetOnline where internet.state == .online: return Activity(.internetOnline, value: 0, label: String(localized: "Internet"))
        case .bluetooth:
            return bluetooth.devices.first.map { Activity(.bluetooth, value: 0, label: String(localized: "Bluetooth"), symbol: $0.symbol, showsPercentage: false) }
        default: return nil
        }
    }
    private func updateKeyboardMonitoring(_ preferences: Preferences) {
        let enabled = shouldMonitorKeyboard(preferences)
        hardwareQueue.async { [weak self] in
            guard let self else { return }
            if enabled { self.keyboardBacklight.start(on: self.hardwareQueue) }
            else { self.keyboardBacklight.stop() }
        }
    }
    private func configureMediaKeys(_ preferences: Preferences) {
        let volume = !sleeping && !preferences.paused && preferences.preference(for: .volume).enabled
        let display = !sleeping && !preferences.paused && preferences.preference(for: .brightness).enabled
        let keyboard = shouldMonitorKeyboard(preferences) && !keyboardUsesRaycast
        mediaKeys.configure(volume: volume, brightness: display, keyboardBrightness: keyboard)
        if volume || display || keyboard { mediaKeys.start() }
        else { mediaKeys.stop() }
    }
    func show(_ activity: Activity, durationOverride: Double? = nil) {
        let preferences = settings.preferences
        guard !sleeping, !preferences.paused, preferences.preference(for: activity.feature).enabled else { return }
        guard !finishHandoff.isImminent(at: ProcessInfo.processInfo.systemUptime) else { return }
        let duration = durationOverride.map(ActivityDuration.validated) ?? preferences.preference(for: activity.feature).duration
        schedule.present(activity, duration: duration, now: ProcessInfo.processInfo.systemUptime,
                         usesDefaultDuration: durationOverride == nil)
        island.show(activity, duration: duration, placement: preferences.placement)
    }
    private func restartChangedDuration() {
        updateCapsLock()
        for entry in schedule.temporaries where entry.usesDefaultDuration {
            let newDuration = settings.preferences.preference(for: entry.activity.feature).duration
            guard newDuration != entry.duration else { continue }
            schedule.present(entry.activity, duration: newDuration, now: ProcessInfo.processInfo.systemUptime)
            island.restart(entry.activity.feature, duration: newDuration)
        }
    }
    private func updateCapsLock() {
        let preferences = settings.preferences
        let active = !sleeping && capsLockActive && !preferences.paused && preferences.preference(for: .capsLock).enabled
        let now = ProcessInfo.processInfo.systemUptime
        let clockEnabled = !sleeping && !preferences.paused && preferences.preference(for: .clockTimer).enabled
        timerVisibility.update(identifier: clockEnabled ? clock.reading?.identifier : nil,
            running: clockActivity?.isActive == true, hovered: island.clockHovered,
            duration: preferences.preference(for: .clockTimer).duration, now: now)
        let deadline = timerVisibility.deadline.flatMap { $0 > now ? $0 : nil }
        if pausedTimerDeadline != deadline {
            pausedTimerWork?.cancel()
            pausedTimerWork = nil
            pausedTimerDeadline = deadline
            if let deadline {
                let work = DispatchWorkItem { [weak self] in self?.updateCapsLock() }
                pausedTimerWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + max(0, deadline - now), execute: work)
            }
        }
        let timerVisible = timerVisibility.isVisible(at: now)
        let hasAlert = clockEnabled && !nativeNotifications.clockActions.isEmpty
        if clockEnabled, let reading = clock.reading, !reading.paused, reading.remaining <= 1 {
            nativeNotifications.expectClockAlert(identifier: reading.identifier)
        }
        finishHandoff.update(identifier: clockEnabled ? clock.reading?.identifier : nil,
            remaining: clock.reading?.remaining, running: clockEnabled && clockActivity?.isActive == true && !hasAlert, now: now)
        if finishHandoff.deadline != finishHandoffDeadline {
            finishHandoffWork?.cancel(); finishHandoffWork = nil
            finishHandoffDeadline = finishHandoff.deadline
            if let deadline = finishHandoffDeadline {
                let work = DispatchWorkItem { [weak self] in
                    guard let self, self.finishHandoff.isImminent(at: ProcessInfo.processInfo.systemUptime) else { return }
                    self.finishHandoffWork = nil
                    self.endTemporaryForClock()
                }
                finishHandoffWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + max(0, deadline - now), execute: work)
            }
        }
        // Preserve the existing final-second handoff into the actionable card.
        if hasAlert && !hadClockAlert { endTemporaryForClock() }
        hadClockAlert = hasAlert
        let timer = hasAlert ? Activity(.clockTimer, value: 0, label: String(localized: "Timer finished"), remainingSeconds: 0) :
            (clockEnabled && timerVisible ? clockActivity : nil)
        let transfer = !preferences.paused && preferences.preference(for: .airDrop).enabled ? airDropActivity : nil
        let offline = !sleeping && !preferences.paused && preferences.keepOfflineVisible &&
            preferences.preference(for: .internetOffline).enabled && internet.state == .offline ?
            Activity(.internetOffline, value: 0, label: String(localized: "Internet"), isPersistentIndicator: true) : nil
        let longRunning = [offline, transfer, timer].compactMap { $0 }
        schedule.setPersistents(longRunning.isEmpty ? (active ? [.preview(.capsLock)] : []) : longRunning)
        island.setPersistents(schedule.persistents)
        if schedule.temporary == nil { island.endTemporary() }
    }
    private func endTemporaryForClock() {
        schedule.endTemporary()
        island.endTemporary()
    }
    private func temporaryExpired() {
        schedule.expire(at: ProcessInfo.processInfo.systemUptime)
        island.expireTemporary()
    }

    private func removeActivity(_ feature: Feature) {
        schedule.remove(feature)
        island.remove(feature)
    }
    private func wirelessConnected(_ activity: Activity) {
        let preferences = settings.preferences
        guard !preferences.paused, preferences.preference(for: activity.feature).enabled else { return }
        connectionAnnouncements.linked(at: ProcessInfo.processInfo.systemUptime)
        onlineAnnouncement?.cancel(); onlineAnnouncement = nil
        removeActivity(.internetOnline)
        removeActivity(activity.feature == .wifi ? .hotspot : .wifi)
        show(activity)
    }
    private func internetChanged(_ state: InternetState, announce: Bool) {
        onlineAnnouncement?.cancel(); onlineAnnouncement = nil
        // Remove the opposite state now. Its remaining duration never keeps a
        // stale internet indication onscreen; the ordinary exit animation stays.
        removeActivity(state == .online ? .internetOffline : .internetOnline)
        updateCapsLock()
        let preferences = settings.preferences
        guard announce, !preferences.paused, !sleeping else { return }
        if state == .offline {
            if !preferences.keepOfflineVisible { show(.preview(.internetOffline)) }
        } else if state == .online && preferences.preference(for: .internetOnline).enabled {
            // Allow the settled Wi-Fi/hotspot event to provide the reconnect
            // confirmation first. Recovery on the same link still gets its HUD.
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.internet.running, self.internet.state == .online,
                      !self.sleeping, !self.settings.preferences.paused,
                      self.connectionAnnouncements.shouldAnnounceOnline(at: ProcessInfo.processInfo.systemUptime) else { return }
                self.onlineAnnouncement = nil
                self.show(.preview(.internetOnline))
            }
            onlineAnnouncement = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
        }
    }

    func preview(_ feature: Feature, notch: Bool? = nil) {
        let activity = Activity.preview(feature, preferences: settings.preferences)
        schedule.present(activity, duration: settings.preferences.preference(for: feature).duration,
                         now: ProcessInfo.processInfo.systemUptime)
        island.show(activity, duration: settings.preferences.preference(for: feature).duration,
                    placement: settings.preferences.placement, previewNotch: notch)
    }
    func stop() {
        shortcutRequest = UUID()
        hotKeys.configure([:])
        dateTimeAlerts.configure(schedule: .off, minutes: 15)
        keyboardBacklightLifecycle.stop()
        diagnostic.shutdown()
        finishHandoffWork?.cancel(); finishHandoffWork = nil
        finishHandoffDeadline = nil; finishHandoff = TimerFinishHandoff(); hadClockAlert = false
        pausedTimerWork?.cancel()
        pausedTimerWork = nil
        pausedTimerDeadline = nil
        timerVisibility = TimerVisibility()
        acceptsShadeUpdates = false
        settings.flush()
        shades.clear()
        wireless.stop()
        internet.stop()
        onlineAnnouncement?.cancel(); onlineAnnouncement = nil
        connectionAnnouncements.reset()
        bluetooth.stop()
        hardwareQueue.async { [weak self] in self?.audio.stopMonitoring(); self?.keyboardBacklight.stop() }
        microphone.stop()
        clock.stop()
        nativeNotifications.stop()
        focus.stop()
        airDrop.stop()
        capsLock.stop()
        schedule.reset()
        hardwareQueue.async { [weak self] in self?.brightness.cancelRamps() }
        mediaKeys.stop()
        battery.stop()
        island.hide(immediately: true)
        subscriptions.removeAll()
        for observer in observations {
            NotificationCenter.default.removeObserver(observer)
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        observations.removeAll()
    }
}
