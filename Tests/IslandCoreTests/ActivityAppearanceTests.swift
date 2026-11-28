import Foundation
import Testing
@testable import IslandCore

struct ActivityAppearanceTests {
    @Test func oldPreferencesGainNewDefaultsWithoutLosingEdits() throws {
        let data = Data(#"{"features":["volume",{"enabled":false,"duration":7},"clockTimer",{"enabled":true,"duration":10}],"chargeTarget":90}"#.utf8)
        var preferences = try JSONDecoder().decode(Preferences.self, from: data)
        preferences.normalize()
        #expect(!preferences.preference(for: .volume).enabled)
        #expect(preferences.preference(for: .volume).duration == 7)
        #expect(preferences.chargeTarget == 90)
        for feature in [Feature.volume, .brightness, .keyboardBrightness, .charging, .powerDisconnected, .chargeTarget, .lowBattery, .lowPowerMode] {
            #expect(preferences.preference(for: feature).showProgressBar == true)
        }
        #expect(preferences.preference(for: .clockTimer).showProgressBar == false)
        #expect(!preferences.showAirPodsCaseBattery)
        #expect(!Feature.airPods.supportsProgressBar)
    }
    @Test func perActivityChoicesRoundTripAndMergeIndependently() throws {
        var baseline = Preferences(); baseline.normalize()
        var current = baseline
        current.features[.volume]?.showProgressBar = false
        current.showAirPodsCaseBattery = true
        var saved = baseline
        saved.features[.volume]?.duration = 15
        saved.features[.brightness]?.showProgressBar = false
        let merged = Preferences.mergingChanges(from: baseline, current: current, saved: saved)
        let roundTrip = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(merged))
        #expect(roundTrip.preference(for: .volume).duration == 15)
        #expect(roundTrip.preference(for: .volume).showProgressBar == false)
        #expect(roundTrip.preference(for: .brightness).showProgressBar == false)
        #expect(roundTrip.preference(for: .charging).showProgressBar == true)
        #expect(roundTrip.showAirPodsCaseBattery)
    }
    @Test func previewsUseTheSameAppearanceAsLiveEvents() {
        var preferences = Preferences()
        preferences.features[.volume] = FeaturePreference(showProgressBar: false)
        preferences.features[.clockTimer] = FeaturePreference(showProgressBar: true)
        preferences.showAirPodsCaseBattery = true
        let appearance = ActivityAppearance(preferences)
        #expect(!Activity.preview(.volume, preferences: preferences).displaysProgressBar)
        #expect(!Activity(.volume, value: 64).applying(appearance).displaysProgressBar)
        #expect(Activity.preview(.clockTimer, preferences: preferences).displaysProgressBar)
        #expect(Activity.preview(.airPods, preferences: preferences).displaysAirPodsCase)
        #expect(!Activity.preview(.airPods, preferences: preferences).displaysProgressBar)
    }
    @Test func percentagesAndTimerProgressHaveHonestBounds() {
        #expect(Activity(.brightness, value: 0).progressFraction == 0)
        #expect(Activity(.keyboardBrightness, value: 100).progressFraction == 1)
        let timer = Activity(.clockTimer, value: 0, remainingSeconds: 30, totalDurationSeconds: 120, showsProgressBar: true)
        #expect(timer.progressFraction == 0.25)
        #expect(Activity(.clockTimer, value: 0, remainingSeconds: 200, totalDurationSeconds: 120).progressFraction == 1)
        #expect(!Activity(.clockTimer, value: 0, remainingSeconds: 30, showsProgressBar: true).displaysProgressBar)
        #expect(!Activity(.clockTimer, value: 0, remainingSeconds: 30, totalDurationSeconds: 0, showsProgressBar: true).displaysProgressBar)
        #expect(Activity(.wifi, value: 100, showsProgressBar: true).progressFraction == nil)
    }
    @Test func caseDataNeverInventsMissingBatteryValuesOrAddsABar() {
        var preferences = Preferences(); preferences.showAirPodsCaseBattery = true
        let appearance = ActivityAppearance(preferences)
        let available = BluetoothConnectionActivity.make(isAirPods: true, airPodsEnabled: true, label: "AirPods", symbol: "airpodspro", batteryPercentage: 75, caseBatteryPercentage: 82).applying(appearance)
        #expect(available.displaysAirPodsCase && available.caseBatteryPercentage == 82)
        #expect(!available.displaysProgressBar)
        let unknown = BluetoothConnectionActivity.make(isAirPods: true, airPodsEnabled: true, label: "AirPods", symbol: "airpodspro", batteryPercentage: nil).applying(appearance)
        #expect(!unknown.showsPercentage && !unknown.displaysAirPodsCase)
        #expect(!Activity(.airPods, value: 75, caseBatteryPercentage: 255, showsAirPodsCaseBattery: true).displaysAirPodsCase)
        #expect(available.applying(ActivityAppearance()).caseBatteryPercentage == 82)
        #expect(!available.applying(ActivityAppearance()).displaysAirPodsCase)
    }
    @Test func timerDurationSurvivesContinuityWithoutChangingItsDenominator() {
        var continuity = ClockContinuity()
        _ = continuity.resolve(ClockReading(identifier: "timer", remaining: 30, paused: false, duration: 120), idle: false, now: 100)
        let next = continuity.resolve(nil, idle: false, now: 110)
        #expect(next?.remaining == 20 && next?.duration == 120)
    }
    @Test func keyboardBrightnessKeysAreIndependentOfDisplayBrightness() {
        #expect(MediaKeyPress(data: (21 << 16) | (0xA << 8))?.key.feature == .keyboardBrightness)
        #expect(MediaKeyPress(data: (22 << 16) | (0xB << 8))?.isDown == false)
        #expect(MediaKey.keyboardBrightnessUp.direction == 1)
        #expect(MediaKey.keyboardBrightnessDown.direction == -1)
        #expect(MediaKey.brightnessUp.feature == .brightness)
    }
    @Test func keyboardBrightnessKeepsFractionalPercentageAndFill() throws {
        var preferences = try JSONDecoder().decode(Preferences.self, from: Data(#"{"finerKeyboardBrightnessSteps":true}"#.utf8))
        let level = Activity(keyboardBrightness: 0.025).applying(ActivityAppearance(preferences))
        #expect(level.percentage == 2.5)
        #expect(level.percentageLabel == 2.5.formatted())
        #expect(level.progressFraction == 0.025)
        #expect(Activity(keyboardBrightness: 0).percentageLabel == "0")
        #expect(Activity(keyboardBrightness: 1).percentageLabel == "100")
        #expect(Activity.preview(.keyboardBrightness, preferences: preferences).percentage == 2.5)
        preferences.features[.keyboardBrightness] = FeaturePreference(showProgressBar: false)
        let withoutBar = Activity.preview(.keyboardBrightness, preferences: preferences)
        #expect(withoutBar.percentage == 2.5 && !withoutBar.displaysProgressBar)
    }
}
