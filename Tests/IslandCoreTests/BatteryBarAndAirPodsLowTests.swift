import Foundation
import Testing
@testable import IslandCore

struct BatteryBarAndAirPodsLowTests {
    private func appearance(fill: Bool, target: Int) -> ActivityAppearance {
        var preferences = Preferences()
        preferences.fillBatteryBarToTarget = fill
        preferences.chargeTarget = target
        return ActivityAppearance(preferences)
    }

    @Test func batteryBarsFillAtTheChargeTargetWhenEnabled() {
        let scaled = appearance(fill: true, target: 80)
        #expect(Activity(.charging, value: 40).applying(scaled).progressFraction == 0.5)
        #expect(Activity(.chargeTarget, value: 80).applying(scaled).progressFraction == 1)
        #expect(Activity(.powerDisconnected, value: 60).applying(scaled).progressFraction == 0.75)
        #expect(Activity(.battery, value: 20).applying(scaled).progressFraction == 0.25)
        #expect(Activity(.lowPowerMode, value: 40).applying(scaled).progressFraction == 0.5)
        // Above the target the bar stays full and the number stays exact.
        let above = Activity(.charging, value: 92).applying(scaled)
        #expect(above.progressFraction == 1 && above.value == 92)
    }

    @Test func warningsAndOtherBarsKeepRealLevels() {
        let scaled = appearance(fill: true, target: 80)
        #expect(Activity(.lowBattery, value: 20).applying(scaled).progressFraction == 0.2)
        #expect(Activity(.volume, value: 40).applying(scaled).progressFraction == 0.4)
        #expect(Activity(.charging, value: 40).applying(appearance(fill: false, target: 80)).progressFraction == 0.4)
        #expect(Activity(.charging, value: 40).applying(appearance(fill: true, target: 100)).progressFraction == 0.4)
    }

    @Test func oldPreferencesDecodeWithNewDefaults() throws {
        let data = Data(#"{"chargeTarget":90}"#.utf8)
        let preferences = try JSONDecoder().decode(Preferences.self, from: data)
        #expect(!preferences.fillBatteryBarToTarget)
        #expect(preferences.airPodsLowThreshold == 20)
        #expect(!preferences.preference(for: .airPodsLowBattery).enabled)
        #expect(!preferences.preference(for: .airPodsCaseLowBattery).enabled)
        #expect(preferences.airPodsCaseLowThreshold == 20)
        var edited = preferences
        edited.fillBatteryBarToTarget = true
        edited.airPodsLowThreshold = 15
        let merged = Preferences.mergingChanges(from: preferences, current: edited, saved: preferences)
        #expect(merged.fillBatteryBarToTarget && merged.airPodsLowThreshold == 15)
    }

    @Test func airPodsSidesTurnRedAtOrBelowTheLowLevel() {
        var preferences = Preferences()
        preferences.showAirPodsCaseBattery = true
        preferences.airPodsLowThreshold = 20
        preferences.airPodsCaseLowThreshold = 10
        preferences.features[.airPodsLowBattery] = FeaturePreference(enabled: true)
        preferences.features[.airPodsCaseLowBattery] = FeaturePreference(enabled: true)
        let appearance = ActivityAppearance(preferences)
        let lowBuds = Activity(.airPods, value: 20, caseBatteryPercentage: 80).applying(appearance)
        #expect(lowBuds.earbudsLow && !lowBuds.caseLow)
        let lowCase = Activity(.airPods, value: 60, caseBatteryPercentage: 10).applying(appearance)
        #expect(!lowCase.earbudsLow && lowCase.caseLow)
        // Each side uses its own level.
        #expect(!Activity(.airPods, value: 60, caseBatteryPercentage: 15).applying(appearance).caseLow)
        // A warning that is off never colours its side.
        preferences.features[.airPodsCaseLowBattery] = FeaturePreference(enabled: false)
        let caseOff = Activity(.airPods, value: 15, caseBatteryPercentage: 5).applying(ActivityAppearance(preferences))
        #expect(caseOff.earbudsLow && !caseOff.caseLow)
        let unknown = Activity(.airPods, value: 0, showsPercentage: false).applying(appearance)
        #expect(!unknown.earbudsLow)
    }

    @Test func lowBatteryWarnsOnceWhenALevelCrossesWhileConnected() {
        var watch = AirPodsLowBattery.Watch()
        typealias L = AirPodsLowBattery.Levels
        // Connecting already low does not warn.
        watch.start("a", L(earbuds: 15, chargingCase: 70))
        #expect(watch.consume("a", L(earbuds: 14, chargingCase: 70), earbuds: 20, chargingCase: 10).isEmpty)
        watch.start("b", L(earbuds: 30, chargingCase: 40))
        #expect(watch.consume("b", L(earbuds: 25, chargingCase: nil), earbuds: 20, chargingCase: 10).isEmpty)
        let crossed = watch.consume("b", L(earbuds: 20, chargingCase: nil), earbuds: 20, chargingCase: 10)
        #expect(crossed.count == 1 && crossed[0].0 == .earbuds && crossed[0].1 == 20)
        #expect(watch.consume("b", L(earbuds: 19, chargingCase: nil), earbuds: 20, chargingCase: 10).isEmpty)
        // The case uses its own level, and the unavailable case kept its last level.
        #expect(watch.consume("b", L(earbuds: nil, chargingCase: 15), earbuds: 20, chargingCase: 10).isEmpty)
        let caseCrossed = watch.consume("b", L(earbuds: nil, chargingCase: 9), earbuds: 20, chargingCase: 10)
        #expect(caseCrossed.count == 1 && caseCrossed[0].0 == .chargingCase && caseCrossed[0].1 == 9)
        // A warning that is off never fires.
        watch.start("d", L(earbuds: 50, chargingCase: 50))
        let earbudsOnly = watch.consume("d", L(earbuds: 5, chargingCase: 5), earbuds: 20, chargingCase: nil)
        #expect(earbudsOnly.count == 1 && earbudsOnly[0].0 == .earbuds)
        watch.forget("d")
        // Unknown devices never warn.
        #expect(watch.consume("c", L(earbuds: 5, chargingCase: nil), earbuds: 20, chargingCase: 10).isEmpty)
        watch.forget("b")
        #expect(watch.devices == ["a"])
    }
}
