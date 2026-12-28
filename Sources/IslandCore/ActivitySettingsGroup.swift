import Foundation

public struct ActivitySettingsGroup: Identifiable {
    public let id: String
    public let title: String
    public let features: [Feature]

    public static func available(hasInternalBattery: Bool) -> [Self] {
        var groups = [
            Self(id: "audio", title: String(localized: "Audio"), features: [.volume, .microphoneMute]),
            Self(id: "display", title: String(localized: "Display & keyboard"), features: [.brightness, .keyboardBrightness, .capsLock])
        ]
        if hasInternalBattery {
            groups.append(Self(id: "battery", title: String(localized: "Battery"), features: [.battery, .charging, .powerDisconnected, .chargeTarget, .lowBattery, .lowPowerMode]))
        }
        groups.append(Self(id: "activities", title: String(localized: "Focus & time"), features: [.focus, .clockTimer, .dateTime]))
        groups.append(Self(id: "connections", title: String(localized: "Connections"), features: [.internetOffline, .internetOnline, .wifi, .hotspot, .bluetooth, .airPods, .airPodsLowBattery, .airPodsCaseLowBattery, .airDrop]))
        return groups
    }
}
