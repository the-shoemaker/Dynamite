import Foundation
import Testing
@testable import IslandCore

struct BluetoothCaseReportTests {
    @Test func reportMatchesTheConnectedDeviceByAddress() {
        let report = Data(#"""
        {"SPBluetoothDataType":[{
          "device_connected":[
            {"AirPods":{"device_address":"AA:BB:CC:DD:EE:01","device_batteryLevelCase":"42%"}},
            {"AirPods":{"device_address":"AA:BB:CC:DD:EE:02","device_batteryLevelCase":"80%"}},
            {"AirPods":{"device_address":"AA:BB:CC:DD:EE:03","device_batteryLevelCase":"0%"}},
            {"AirPods":{"device_address":"AA:BB:CC:DD:EE:04","device_batteryLevelCase":"255%"}},
            {"AirPods":{"device_address":"AA:BB:CC:DD:EE:05"}}
          ],
          "device_not_connected":[{"AirPods":{"device_address":"AA:BB:CC:DD:EE:06","device_batteryLevelCase":"90%"}}]
        }]}
        """#.utf8)
        #expect(BluetoothCaseReport.caseLevel(in: report, for: "aa-bb-cc-dd-ee-02") == 80)
        #expect(BluetoothCaseReport.caseLevel(in: report, for: "aabbccddee03") == 0)
        for missing in ["aabbccddee04", "aabbccddee05", "aabbccddee06", "", "aabbccddee0z"] {
            #expect(BluetoothCaseReport.caseLevel(in: report, for: missing) == nil)
        }
    }

    @Test func lateCaseReadingUpdatesWithoutReopeningOrExtendingTheAlert() {
        var preferences = Preferences()
        preferences.showAirPodsCaseBattery = true
        let initial = Activity(.airPods, value: 91)
        let updated = Activity(.airPods, value: 91, caseBatteryPercentage: 80)
        var schedule = ActivitySchedule()
        schedule.present(initial, duration: 2, now: 10)
        schedule.update(updated)
        #expect(schedule.temporary?.applying(ActivityAppearance(preferences)).displaysAirPodsCase == true)
        #expect(schedule.expiresAt == 12)
        schedule.expire(at: 12)
        schedule.update(updated)
        #expect(schedule.temporary == nil)
    }
}
