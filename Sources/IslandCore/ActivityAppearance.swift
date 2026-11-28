import Foundation

/// Presentation options are resolved once and shared by live activities and previews.
public struct ActivityAppearance: Equatable {
    public let progressBars: [Feature: Bool]
    public let showAirPodsCaseBattery: Bool
    public init(_ preferences: Preferences = Preferences()) {
        progressBars = Dictionary(uniqueKeysWithValues: Feature.allCases.map {
            ($0, preferences.preference(for: $0).showProgressBar == true)
        })
        showAirPodsCaseBattery = preferences.showAirPodsCaseBattery
    }
}
