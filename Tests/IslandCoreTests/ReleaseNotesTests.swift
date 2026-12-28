import Foundation
import Testing
@testable import IslandCore

struct ReleaseNotesTests {
    @Test func readsDateHeadlineAndGroups() throws {
        let notes = try #require(ReleaseNotes(version: "1.2.0", markdown: """
        <!-- 2026-12-28 | A headline -->
        ### New
        - First
        - Second

        ### Fixed
        - Third
        ### Empty
        """))
        #expect(notes.day == DateComponents(year: 2026, month: 12, day: 28))
        #expect(notes.headline == "A headline")
        #expect(notes.groups.map(\.title) == ["New", "Fixed"])
        #expect(notes.groups[0].points == ["First", "Second"])
    }
    @Test func plainListsWorkAndOtherFilesAreIgnored() {
        #expect(ReleaseNotes(version: "1.0.0", markdown: "Intro\n- Only")?.groups == [.init(title: "", points: ["Only"])])
        #expect(ReleaseNotes(version: "README", markdown: "- Point") == nil)
        #expect(ReleaseNotes(version: "1.0.0", markdown: "No points") == nil)
    }
    @Test func everyShippedFileIsReadableAndNewestIsFirst() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("release-notes")
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".md") }
        let notes = ReleaseNotes.load(from: folder)
        #expect(notes.count == files.count)
        #expect(notes.allSatisfy { $0.day != nil && $0.headline != nil })
        let ordered = zip(notes, notes.dropFirst()).allSatisfy { $0.version.compare($1.version, options: .numeric) == .orderedDescending }
        #expect(ordered)
    }
    @Test func germanNotesHaveTheSameDaysAndGroups() {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("release-notes")
        let english = ReleaseNotes.load(from: folder), german = ReleaseNotes.load(from: folder, language: "de")
        #expect(english.map(\.version) == german.map(\.version))
        for (one, other) in zip(english, german) {
            #expect(one.headline != other.headline, "\(one.version) has no German notes")
            #expect(one.day == other.day)
            #expect(one.groups.map(\.title) == other.groups.map(\.title))
            #expect(one.groups.allSatisfy { ["New", "Better", "Fixed"].contains($0.title) })
        }
        #expect(ReleaseNotes.load(from: folder, language: "fr") == english)
    }
}
