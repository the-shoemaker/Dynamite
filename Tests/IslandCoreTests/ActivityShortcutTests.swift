import Foundation
import Testing
@testable import IslandCore

struct ActivityShortcutTests {
    @Test func shortcutsPersistAndMergeWithoutReplacingAnotherActivity() throws {
        let initial = try JSONDecoder().decode(Preferences.self, from: Data("{}".utf8))
        #expect(initial.activityShortcuts.isEmpty)
        #expect(initial.dateTimeSchedule == .off)
        var current = initial
        var saved = initial
        let battery = ActivityShortcut(keyCode: 11, modifiers: ActivityShortcut.command | ActivityShortcut.shift, keyLabel: "B")
        let date = ActivityShortcut(keyCode: 2, modifiers: ActivityShortcut.control | ActivityShortcut.option, keyLabel: "D", durationOverride: 10)
        current.activityShortcuts[Feature.battery.rawValue] = battery
        saved.activityShortcuts[Feature.dateTime.rawValue] = date
        saved.dateTimeSchedule = .hourly
        let merged = Preferences.mergingChanges(from: initial, current: current, saved: saved)
        let roundTrip = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(merged))
        #expect(roundTrip.activityShortcuts == [Feature.battery.rawValue: battery, Feature.dateTime.rawValue: date])
        #expect(roundTrip.activityShortcuts[Feature.battery.rawValue]?.durationOverride == nil)
        #expect(roundTrip.activityShortcuts[Feature.dateTime.rawValue]?.durationOverride == 10)
        #expect(roundTrip.dateTimeSchedule == .hourly)
        #expect(battery.label == "⇧⌘B")
        #expect(battery.conflicts(with: ActivityShortcut(keyCode: 11, modifiers: battery.modifiers, keyLabel: "X")))
        #expect(!ActivityShortcut(keyCode: 11, modifiers: ActivityShortcut.shift, keyLabel: "B").isValid)
    }

    @Test func shortcutDurationAppliesToOnePresentation() throws {
        let old = try JSONDecoder().decode(ActivityShortcut.self,
            from: Data(#"{"keyCode":2,"modifiers":4,"keyLabel":"D"}"#.utf8))
        #expect(old.durationOverride == nil)
        var schedule = ActivitySchedule()
        let date = Activity(dateTime: Date())
        schedule.present(date, duration: 10, now: 0, usesDefaultDuration: false)
        #expect(schedule.temporaries.first?.usesDefaultDuration == false)
        #expect(schedule.expiresAt == 10)
        schedule.present(date, duration: 2, now: 4)
        #expect(schedule.temporaries.first?.usesDefaultDuration == true)
        #expect(schedule.expiresAt == 6)
    }

    @Test func dateUsesLocalCalendarAndHourlyScheduleFollowsTheClock() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Zurich"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 16, minute: 13)))
        let reading = ActivityDateTime(now, calendar: calendar)
        #expect(reading.date == "30.11")
        #expect(reading.time == "16:13")
        #expect(DateTimeSchedule.off.next(after: now, minutes: 15, calendar: calendar) == nil)
        #expect(DateTimeSchedule.hourly.next(after: now, minutes: 15, calendar: calendar) == now.addingTimeInterval(47 * 60))
        #expect(DateTimeSchedule.interval.next(after: now, minutes: 7, calendar: calendar) == now.addingTimeInterval(7 * 60))
        #expect(DateTimeSchedule.interval.next(after: now, minutes: 0, calendar: calendar) == now.addingTimeInterval(60))
    }
}
