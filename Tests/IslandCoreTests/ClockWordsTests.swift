import Testing
@testable import IslandCore

struct ClockWordsTests {
    @Test func englishAlwaysWorks() {
        for button in ClockWords.Button.allCases { #expect(ClockWords.button(button.rawValue) == button) }
        #expect(ClockWords.button("Lap") == nil)
        #expect(ClockWords.isClock("clock"))
        #expect(!ClockWords.isClock("Calendar"))
    }
    /// From Apple's own translations on this Mac.
    @Test func germanAndFrenchWork() {
        #expect(ClockWords.button("Weiter") == .resume)
        #expect(ClockWords.button("Stoppen") == .stop)
        #expect(ClockWords.button("Wiederholen") == .repeat)
        #expect(ClockWords.button("Reprendre") == .resume)
        #expect(ClockWords.isClock("Uhr"))
        #expect(ClockWords.isClock("horloge"))
    }
}
