import Foundation

/// Presentation options are resolved once and shared by live activities and previews.
public struct ActivityAppearance: Equatable {
    public let progressBars: [Feature: Bool]
    public let showAirPodsCaseBattery: Bool
    /// The charge target when Mac battery bars should be full there, else nil.
    public let batteryBarCeiling: Int?
    /// Thresholds of the enabled AirPods warnings; nil when that warning is off.
    public let airPodsLowThreshold: Int?
    public let airPodsCaseLowThreshold: Int?
    public init(_ preferences: Preferences = Preferences()) {
        progressBars = Dictionary(uniqueKeysWithValues: Feature.allCases.map {
            ($0, preferences.preference(for: $0).showProgressBar == true)
        })
        showAirPodsCaseBattery = preferences.showAirPodsCaseBattery
        batteryBarCeiling = preferences.fillBatteryBarToTarget && preferences.chargeTarget < 100 ? preferences.chargeTarget : nil
        let airPods = preferences.preference(for: .airPods).enabled
        airPodsLowThreshold = airPods && preferences.preference(for: .airPodsLowBattery).enabled ? preferences.airPodsLowThreshold : nil
        airPodsCaseLowThreshold = airPods && preferences.preference(for: .airPodsCaseLowBattery).enabled ? preferences.airPodsCaseLowThreshold : nil
    }
}
