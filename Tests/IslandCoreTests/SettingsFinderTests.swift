import Testing
@testable import IslandCore

struct SettingsFinderTests {
    private let entries = SettingsEntry.all(features: Feature.allCases, shortcuts: [.battery], raycastHelper: true)
    private func first(_ text: String) -> String? { SettingsHit.find(text, in: entries).first?.entry.title }

    @Test(arguments: [("open at login", "Open at login"), ("autostart", "Open at login"), ("wifi", "Wi-Fi connected"),
                      ("how do I turn off the battery", "Battery"), ("dnd", "Focus"), ("ping", "Ping target"),
                      ("licenses", "Acknowledgements"), ("quit", "Quit Dynamite"), ("cpu", "Performance test"),
                      ("general", "General"), ("volume", "Volume"), ("menu bar", "Show in menu bar")])
    func findsByNameAndByOtherWords(text: String, title: String) { #expect(first(text) == title) }

    @Test func toleratesTypos() {
        #expect(first("brigthness") == "Brightness")
        #expect(first("accesibility") == "Accessibility")
    }
    @Test func anActivitysNameAloneDoesNotListItsDetails() {
        #expect(!SettingsHit.find("caps lock", in: entries).contains { $0.entry.title == "Preview for" })
        #expect(first("caps lock duration") != nil)
    }
    @Test func findsNothingForNonsense() {
        #expect(SettingsHit.find("", in: entries).isEmpty)
        #expect(SettingsHit.find("  … ", in: entries).isEmpty)
        #expect(SettingsHit.find("xqzvw", in: entries).isEmpty)
        #expect(SettingsHit.find(String(repeating: "long ", count: 5000), in: entries).count <= 24)
    }
    @Test func everyEntryIsUnique() {
        #expect(Set(entries.map(\.id)).count == entries.count)
        #expect(!SettingsEntry.all(features: [.volume], shortcuts: [], raycastHelper: false).contains { $0.title == "Raycast helper" || $0.title == "Battery" })
    }
}
