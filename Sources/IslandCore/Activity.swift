import Foundation

public enum Feature: String, Codable, CaseIterable, Identifiable, Sendable {
    case volume, microphoneMute, brightness, keyboardBrightness, battery, charging, powerDisconnected, chargeTarget, lowBattery, lowPowerMode, capsLock, hotspot, wifi, internetOffline, internetOnline, bluetooth, airPods, airPodsLowBattery, airPodsCaseLowBattery, focus, clockTimer, dateTime, airDrop
    public var id: String { rawValue }
    public var defaultDuration: Double { [.lowBattery, .airPodsLowBattery, .airPodsCaseLowBattery].contains(self) ? 5 : 2 }
    public var title: String {
        switch self {
        case .volume: return String(localized: "Volume")
        case .microphoneMute: return String(localized: "Microphone mute")
        case .brightness: return String(localized: "Brightness")
        case .keyboardBrightness: return String(localized: "Keyboard brightness")
        case .battery: return String(localized: "Battery")
        case .charging: return String(localized: "Charging")
        case .powerDisconnected: return String(localized: "Power disconnected")
        case .chargeTarget: return String(localized: "Charge target")
        case .lowBattery: return String(localized: "Low battery")
        case .lowPowerMode: return String(localized: "Low Power Mode")
        case .capsLock: return String(localized: "Caps Lock")
        case .hotspot: return String(localized: "Hotspot connected")
        case .wifi: return String(localized: "Wi-Fi connected")
        case .internetOffline: return String(localized: "Internet offline")
        case .internetOnline: return String(localized: "Internet online")
        case .bluetooth: return String(localized: "Bluetooth connected")
        case .airPods: return String(localized: "AirPods battery")
        case .airPodsLowBattery: return String(localized: "AirPods low battery")
        case .airPodsCaseLowBattery: return String(localized: "AirPods case low battery")
        case .focus: return String(localized: "Focus")
        case .clockTimer: return String(localized: "Clock timers")
        case .dateTime: return String(localized: "Date & time")
        case .airDrop: return String(localized: "AirDrop")
        }
    }
    public var symbol: String {
        switch self {
        case .volume: return "speaker.wave.2.fill"
        case .microphoneMute: return "mic.slash.fill"
        case .brightness: return "sun.max.fill"
        case .keyboardBrightness: return "light.max"
        case .battery: return "battery.75percent"
        case .charging: return "battery.100percent.bolt"
        case .powerDisconnected: return "battery.75percent"
        case .chargeTarget: return "battery.100percent"
        case .lowBattery: return "battery.25percent"
        case .lowPowerMode: return "battery.75percent"
        case .capsLock: return "capslock.fill"
        case .hotspot: return "personalhotspot"
        case .wifi: return "wifi"
        case .internetOffline: return "wifi.slash"
        case .internetOnline: return "network"
        case .bluetooth: return "bluetooth" // Rendered with the shared vector BluetoothGlyph.
        case .airPods: return "airpodspro"
        case .airPodsLowBattery: return "airpodspro"
        case .airPodsCaseLowBattery: return "airpodspro.chargingcase.wireless"
        case .focus: return "moon.fill"
        case .clockTimer: return "timer"
        case .dateTime: return "calendar"
        case .airDrop: return "airdrop"
        }
    }
    public var supportsProgressBar: Bool {
        [.volume, .brightness, .keyboardBrightness, .battery, .charging, .powerDisconnected, .chargeTarget, .lowBattery, .lowPowerMode, .clockTimer].contains(self)
    }
    public var defaultShowsProgressBar: Bool { supportsProgressBar && self != .clockTimer }
    /// Mac battery bars that can be drawn full at the charge target. Low battery
    /// is a warning and always shows the real level.
    public var fillsToChargeTarget: Bool {
        [.battery, .charging, .powerDisconnected, .chargeTarget, .lowPowerMode].contains(self)
    }
}

public struct FeaturePreference: Codable, Equatable {
    public var enabled: Bool
    public var duration: Double
    public var showProgressBar: Bool?
    public init(enabled: Bool = true, duration: Double = 2, showProgressBar: Bool? = nil) {
        self.enabled = enabled
        self.duration = duration
        self.showProgressBar = showProgressBar
    }
}

public enum DisplayPlacement: String, Codable, CaseIterable {
    case pointer, main, all
    public var title: String {
        switch self {
        case .pointer: return String(localized: "Display with pointer")
        case .main: return String(localized: "Main display")
        case .all: return String(localized: "All displays")
        }
    }
}

public struct Preferences: Codable, Equatable {
    public var features: [Feature: FeaturePreference] = [:]
    public var chargeTarget = 80
    public var lowThreshold = 20
    public var placement: DisplayPlacement = .pointer
    public var paused = false
    public var showMenuBarIcon = true
    public var keepSettingsOnTop = true
    public var vividCompatibility = true
    public var smoothBrightness = true
    public var keepOfflineVisible = false
    public var internetProbeAddress = InternetProbeSettings.defaultAddress
    public var showAirPodsCaseBattery = false
    /// Mac battery bars are drawn full at `chargeTarget`; the number stays exact.
    public var fillBatteryBarToTarget = false
    /// Earbud and case warning levels. With a warning on, levels at or below
    /// its threshold are also red on the AirPods activity.
    public var airPodsLowThreshold = 20
    public var airPodsCaseLowThreshold = 20
    public var activityShortcuts: [String: ActivityShortcut] = [:]
    public var dateTimeSchedule = DateTimeSchedule.off
    public var dateTimeIntervalMinutes = 15
    public init() {}
    private enum CodingKeys: String, CodingKey {
        case features, chargeTarget, lowThreshold, placement, paused, showMenuBarIcon, keepSettingsOnTop, vividCompatibility, smoothBrightness, keepOfflineVisible, internetProbeAddress, showAirPodsCaseBattery, fillBatteryBarToTarget, airPodsLowThreshold, airPodsCaseLowThreshold
        case activityShortcuts, dateTimeSchedule, dateTimeIntervalMinutes
    }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // Unknown feature names from another app version must not discard every
        // saved duration. Swift's enum-key dictionaries use an alternating array.
        let stored = try values.decodeIfPresent([StoredFeatureKey: FeaturePreference].self, forKey: .features) ?? [:]
        features = Dictionary(uniqueKeysWithValues: stored.compactMap { key, value in
            Feature(rawValue: key.rawValue).map { ($0, value) }
        })
        chargeTarget = try values.decodeIfPresent(Int.self, forKey: .chargeTarget) ?? 80
        lowThreshold = try values.decodeIfPresent(Int.self, forKey: .lowThreshold) ?? 20
        placement = try values.decodeIfPresent(DisplayPlacement.self, forKey: .placement) ?? .pointer
        paused = try values.decodeIfPresent(Bool.self, forKey: .paused) ?? false
        showMenuBarIcon = try values.decodeIfPresent(Bool.self, forKey: .showMenuBarIcon) ?? true
        keepSettingsOnTop = try values.decodeIfPresent(Bool.self, forKey: .keepSettingsOnTop) ?? true
        vividCompatibility = try values.decodeIfPresent(Bool.self, forKey: .vividCompatibility) ?? true
        smoothBrightness = try values.decodeIfPresent(Bool.self, forKey: .smoothBrightness) ?? true
        keepOfflineVisible = try values.decodeIfPresent(Bool.self, forKey: .keepOfflineVisible) ?? false
        internetProbeAddress = try values.decodeIfPresent(String.self, forKey: .internetProbeAddress) ?? InternetProbeSettings.defaultAddress
        showAirPodsCaseBattery = try values.decodeIfPresent(Bool.self, forKey: .showAirPodsCaseBattery) ?? false
        fillBatteryBarToTarget = (try? values.decodeIfPresent(Bool.self, forKey: .fillBatteryBarToTarget)) ?? false
        airPodsLowThreshold = (try? values.decodeIfPresent(Int.self, forKey: .airPodsLowThreshold)) ?? 20
        airPodsCaseLowThreshold = (try? values.decodeIfPresent(Int.self, forKey: .airPodsCaseLowThreshold)) ?? 20
        activityShortcuts = (try? values.decode([String: ActivityShortcut].self, forKey: .activityShortcuts)) ?? [:]
        dateTimeSchedule = (try? values.decode(DateTimeSchedule.self, forKey: .dateTimeSchedule)) ?? .off
        dateTimeIntervalMinutes = (try? values.decode(Int.self, forKey: .dateTimeIntervalMinutes)) ?? 15
    }
    public func preference(for feature: Feature) -> FeaturePreference {
        var value = features[feature] ?? FeaturePreference(enabled: ![.lowBattery, .airPodsLowBattery, .airPodsCaseLowBattery, .focus, .internetOffline, .internetOnline].contains(feature), duration: feature.defaultDuration)
        value.showProgressBar = feature.supportsProgressBar && (value.showProgressBar ?? feature.defaultShowsProgressBar)
        return value
    }
    public mutating func normalize() {
        chargeTarget = min(100, max(50, chargeTarget))
        lowThreshold = min(40, max(5, lowThreshold))
        airPodsLowThreshold = min(40, max(5, airPodsLowThreshold))
        airPodsCaseLowThreshold = min(40, max(5, airPodsCaseLowThreshold))
        internetProbeAddress = InternetProbeSettings.normalizedAddress(internetProbeAddress) ?? InternetProbeSettings.defaultAddress
        dateTimeIntervalMinutes = min(1440, max(1, dateTimeIntervalMinutes))
        var acceptedShortcuts: [ActivityShortcut] = []
        for feature in Feature.allCases {
            var pref = preference(for: feature)
            pref.duration = ActivityDuration.validated(pref.duration)
            features[feature] = pref
            if var shortcut = activityShortcuts[feature.rawValue] {
                if shortcut.isValid && !acceptedShortcuts.contains(where: { $0.conflicts(with: shortcut) }) {
                    shortcut.durationOverride = shortcut.durationOverride.map(ActivityDuration.validated)
                    activityShortcuts[feature.rawValue] = shortcut
                    acceptedShortcuts.append(shortcut)
                } else { activityShortcuts.removeValue(forKey: feature.rawValue) }
            }
        }
    }
    public static func mergingChanges(from baseline: Self, current: Self, saved: Self) -> Self {
        var result = saved
        for feature in Feature.allCases {
            let old = baseline.preference(for: feature)
            let new = current.preference(for: feature)
            var stored = result.preference(for: feature)
            if old.enabled != new.enabled { stored.enabled = new.enabled }
            if old.duration != new.duration { stored.duration = new.duration }
            if old.showProgressBar != new.showProgressBar { stored.showProgressBar = new.showProgressBar }
            result.features[feature] = stored
            if baseline.activityShortcuts[feature.rawValue] != current.activityShortcuts[feature.rawValue] {
                result.activityShortcuts[feature.rawValue] = current.activityShortcuts[feature.rawValue]
            }
        }
        func merge<T: Equatable>(_ key: WritableKeyPath<Self, T>) {
            if current[keyPath: key] != baseline[keyPath: key] { result[keyPath: key] = current[keyPath: key] }
        }
        merge(\.chargeTarget); merge(\.lowThreshold); merge(\.placement); merge(\.paused)
        merge(\.showMenuBarIcon); merge(\.keepSettingsOnTop); merge(\.vividCompatibility)
        merge(\.smoothBrightness); merge(\.keepOfflineVisible); merge(\.internetProbeAddress)
        merge(\.showAirPodsCaseBattery); merge(\.fillBatteryBarToTarget); merge(\.airPodsLowThreshold); merge(\.airPodsCaseLowThreshold)
        merge(\.dateTimeSchedule); merge(\.dateTimeIntervalMinutes)
        result.normalize()
        return result
    }
}

private struct StoredFeatureKey: Codable, Hashable {
    let rawValue: String
    init(from decoder: Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        try value.encode(rawValue)
    }
}

public struct Activity: Equatable {
    public let feature: Feature
    private let originalValue: Int
    private var keyboardBrightnessLevel: Double?
    public var percentage: Double { keyboardBrightnessLevel.map { $0 * 100 } ?? Double(originalValue) }
    public var value: Int { Int(percentage.rounded()) }
    public var percentageLabel: String {
        guard keyboardBrightnessLevel != nil else { return String(originalValue) }
        return percentage.formatted(.number.precision(.fractionLength(0...1)))
    }
    public let label: String
    public let symbol: String
    public let isBoosted: Bool
    public let isActive: Bool
    public let remainingSeconds: Int?
    public let sourceDisplayID: UInt32?
    public let isPersistentIndicator: Bool
    public let showsPercentage: Bool
    public let totalDurationSeconds: Int?
    public let caseBatteryPercentage: Int?
    public private(set) var dateTime: Date?
    public var showsProgressBar: Bool
    public var showsAirPodsCaseBattery: Bool
    /// Battery level drawn as a full bar (the charge target), when enabled.
    public private(set) var progressCeiling: Int?
    /// AirPods levels at or below these are shown as low (nil: that warning is off).
    public private(set) var airPodsLowThreshold: Int?
    public private(set) var airPodsCaseLowThreshold: Int?
    public init(_ feature: Feature, value: Int, label: String? = nil, symbol: String? = nil, isBoosted: Bool = false, isActive: Bool = true, sourceDisplayID: UInt32? = nil, remainingSeconds: Int? = nil, isPersistentIndicator: Bool = false, showsPercentage: Bool = true, totalDurationSeconds: Int? = nil, caseBatteryPercentage: Int? = nil, showsProgressBar: Bool? = nil, showsAirPodsCaseBattery: Bool = false) {
        self.feature = feature
        self.originalValue = max(0, min(100, value))
        self.label = label ?? feature.title
        self.symbol = symbol ?? ([.battery, .powerDisconnected, .lowPowerMode].contains(feature) ? "battery.\(min(100, max(0, ((value + 12) / 25) * 25)))percent" : feature.symbol)
        self.isBoosted = feature == .brightness && isBoosted
        self.isActive = isActive
        self.sourceDisplayID = sourceDisplayID
        self.remainingSeconds = remainingSeconds.map { max(0, $0) }
        self.isPersistentIndicator = isPersistentIndicator
        self.showsPercentage = showsPercentage
        self.totalDurationSeconds = totalDurationSeconds.flatMap { $0 > 0 ? $0 : nil }
        self.caseBatteryPercentage = caseBatteryPercentage.flatMap { (0...100).contains($0) ? $0 : nil }
        self.showsProgressBar = feature.supportsProgressBar && (showsProgressBar ?? feature.defaultShowsProgressBar)
        self.showsAirPodsCaseBattery = showsAirPodsCaseBattery
    }
    public init(keyboardBrightness level: Double) {
        self.init(.keyboardBrightness, value: 0)
        keyboardBrightnessLevel = level.isFinite ? min(1, max(0, level)) : 0
    }
    public init(dateTime: Date) {
        self.init(.dateTime, value: 0, showsPercentage: false)
        self.dateTime = dateTime
    }
    public var progressFraction: Double? {
        guard feature.supportsProgressBar else { return nil }
        if feature == .clockTimer {
            guard let remainingSeconds, let totalDurationSeconds else { return nil }
            return min(1, max(0, Double(remainingSeconds) / Double(totalDurationSeconds)))
        }
        if let progressCeiling, progressCeiling < 100, feature.fillsToChargeTarget {
            return min(1, Double(originalValue) / Double(progressCeiling))
        }
        return keyboardBrightnessLevel ?? Double(originalValue) / 100
    }
    private var isAirPodsLevel: Bool { [.airPods, .airPodsLowBattery, .airPodsCaseLowBattery].contains(feature) }
    /// The earbud side (icon and percentage) is at or below the AirPods low level.
    public var earbudsLow: Bool {
        guard isAirPodsLevel, showsPercentage, let airPodsLowThreshold else { return false }
        return originalValue <= airPodsLowThreshold
    }
    /// The case side is at or below the case low level.
    public var caseLow: Bool {
        guard isAirPodsLevel, let caseBatteryPercentage, let airPodsCaseLowThreshold else { return false }
        return caseBatteryPercentage <= airPodsCaseLowThreshold
    }
    public var displaysProgressBar: Bool { showsProgressBar && progressFraction != nil }
    public var displaysAirPodsCase: Bool { feature == .airPods && showsAirPodsCaseBattery && caseBatteryPercentage != nil }
    public func applying(_ appearance: ActivityAppearance) -> Self {
        var result = self
        result.showsProgressBar = appearance.progressBars[feature] == true
        result.showsAirPodsCaseBattery = appearance.showAirPodsCaseBattery
        result.progressCeiling = feature.fillsToChargeTarget ? appearance.batteryBarCeiling : nil
        result.airPodsLowThreshold = isAirPodsLevel ? appearance.airPodsLowThreshold : nil
        result.airPodsCaseLowThreshold = isAirPodsLevel ? appearance.airPodsCaseLowThreshold : nil
        return result
    }
    public static func preview(_ feature: Feature, preferences: Preferences? = nil) -> Activity {
        previewContent(feature, preferences: preferences).applying(ActivityAppearance(preferences ?? Preferences()))
    }
    private static func previewContent(_ feature: Feature, preferences: Preferences?) -> Activity {
        switch feature {
        case .volume: return Activity(feature, value: 64)
        case .microphoneMute: return Activity(feature, value: 0, label: String(localized: "Microphone"), isActive: false)
        case .brightness: return Activity(feature, value: 72)
        case .keyboardBrightness: return Activity(keyboardBrightness: 0.025)
        case .battery: return Activity(feature, value: 68)
        case .charging: return Activity(feature, value: 68)
        case .powerDisconnected: return Activity(feature, value: 68, label: String(localized: "On battery"))
        case .chargeTarget:
            let target = preferences?.chargeTarget ?? 80
            return Activity(feature, value: target, label: target == 100 ? String(localized: "Fully charged") : String(localized: "Target reached"))
        case .lowBattery: return Activity(feature, value: preferences?.lowThreshold ?? 20, label: String(localized: "Battery low"))
        case .lowPowerMode: return Activity(feature, value: 68, label: String(localized: "Low Power Mode"))
        case .capsLock: return Activity(feature, value: 0, label: String(localized: "Caps Lock"))
        case .hotspot: return Activity(feature, value: 0, label: String(localized: "Hotspot"))
        case .wifi: return Activity(feature, value: 0, label: String(localized: "Wi-Fi"))
        case .internetOffline: return Activity(feature, value: 0, label: String(localized: "Internet"), isPersistentIndicator: preferences?.keepOfflineVisible == true)
        case .internetOnline: return Activity(feature, value: 0, label: String(localized: "Internet"))
        case .bluetooth: return Activity(feature, value: 0, label: String(localized: "Bluetooth"))
        case .airPods: return Activity(feature, value: 75, label: String(localized: "AirPods"), caseBatteryPercentage: 82)
        case .airPodsLowBattery:
            return AirPodsLowBattery.activity(.earbuds, level: preferences?.airPodsLowThreshold ?? 20, symbol: "airpodspro")
        case .airPodsCaseLowBattery:
            return AirPodsLowBattery.activity(.chargingCase, level: preferences?.airPodsCaseLowThreshold ?? 20, symbol: "airpodspro")
        case .focus: return Activity(feature, value: 0, label: String(localized: "Focus"))
        case .clockTimer: return Activity(feature, value: 0, label: String(localized: "Timer"), remainingSeconds: 119, totalDurationSeconds: 180)
        case .dateTime: return Activity(dateTime: Date())
        case .airDrop: return Activity(feature, value: 100, label: String(localized: "Received"))
        }
    }
}

public struct BatterySnapshot: Equatable {
    public let percent: Int
    public let pluggedIn: Bool
    public let charging: Bool
    public let lowPowerMode: Bool
    public init(percent: Int, pluggedIn: Bool, charging: Bool, lowPowerMode: Bool = false) {
        self.percent = max(0, min(100, percent))
        self.pluggedIn = pluggedIn
        self.charging = charging
        self.lowPowerMode = lowPowerMode
    }
}

/// Edges only. The initial reading and unchanged notifications never announce.
public struct BatteryTransitions {
    private var previous: BatterySnapshot?
    public init() {}
    public mutating func reset(to snapshot: BatterySnapshot?) { previous = snapshot }
    public mutating func consume(_ next: BatterySnapshot, preferences: Preferences) -> [Activity] {
        defer { previous = next }
        guard let old = previous, !preferences.paused else { return [] }
        var result: [Activity] = []
        if old.lowPowerMode != next.lowPowerMode {
            result.append(Activity(.lowPowerMode, value: next.percent,
                label: next.lowPowerMode ? String(localized: "Low Power Mode") : String(localized: "Low Power Mode off"), isActive: next.lowPowerMode))
        }
        if next.pluggedIn && !old.pluggedIn {
            result.append(Activity(.charging, value: next.percent,
                label: next.charging ? String(localized: "Charging") : String(localized: "Power connected")))
        }
        if old.pluggedIn && !next.pluggedIn {
            result.append(Activity(.powerDisconnected, value: next.percent, label: String(localized: "On battery")))
        }
        if next.pluggedIn && old.percent < preferences.chargeTarget && next.percent >= preferences.chargeTarget {
            result.append(Activity(.chargeTarget, value: next.percent,
                label: next.percent == 100 ? String(localized: "Fully charged") : String(localized: "Target reached")))
        }
        if !next.pluggedIn && next.percent <= preferences.lowThreshold &&
            (old.percent > preferences.lowThreshold || old.pluggedIn) {
            result.append(Activity(.lowBattery, value: next.percent, label: String(localized: "Battery low")))
        }
        return result.filter { preferences.preference(for: $0.feature).enabled }
    }
}

public enum MediaKey: Int {
    case volumeUp = 0, volumeDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7, keyboardBrightnessUp = 21, keyboardBrightnessDown = 22
    public var feature: Feature {
        switch self {
        case .brightnessUp, .brightnessDown: return .brightness
        case .keyboardBrightnessUp, .keyboardBrightnessDown: return .keyboardBrightness
        default: return .volume
        }
    }
    public var direction: Float {
        self == .volumeUp || self == .brightnessUp || self == .keyboardBrightnessUp ? 1 : -1
    }
}

public struct MediaKeyPress {
    public let key: MediaKey
    public let isDown: Bool
    public init?(data: Int) {
        guard let key = MediaKey(rawValue: (data >> 16) & 0xFFFF) else { return nil }
        let state = (data >> 8) & 0xFF
        guard state == 0xA || state == 0xB else { return nil }
        self.key = key
        self.isDown = state == 0xA
    }
}
