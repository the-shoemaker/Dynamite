import Foundation

/// One version's notes, read from `release-notes/<version>.md`. The same file
/// is the GitHub release text, the update window and "What's New" in About.
///
///     <!-- 2026-12-28 07:43 | Headline -->
///     ### New
///     - A point
public struct ReleaseNotes: Identifiable, Equatable {
    public struct Group: Identifiable, Equatable {
        public let title: String
        public var points: [String]
        public var id: String { title }
    }
    public let version: String
    /// When it came out, in Swiss time. Hour and minute are nil if only the day is known.
    public let day: DateComponents?
    public let headline: String?
    public let groups: [Group]
    public var id: String { version }

    public init?(version: String, markdown: String) {
        guard !version.isEmpty, version.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ Int($0) != nil }) else { return nil }
        var day: DateComponents?
        var headline: String?
        var groups: [Group] = []
        for line in markdown.components(separatedBy: .newlines).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("<!--"), line.hasSuffix("-->"), headline == nil {
                let parts = line.dropFirst(4).dropLast(3).split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                if let when = (parts.first ?? "").wholeMatch(of: #/(\d{4})-(\d{2})-(\d{2})(?: ([01]\d|2[0-3]):([0-5]\d))?/#)?.output {
                    day = DateComponents(year: Int(when.1), month: Int(when.2), day: Int(when.3), hour: when.4.flatMap { Int($0) }, minute: when.5.flatMap { Int($0) })
                }
                if parts.count == 2 { headline = parts[1] }
            } else if line.hasPrefix("### ") {
                groups.append(Group(title: String(line.dropFirst(4)), points: []))
            } else if line.hasPrefix("- ") {
                if groups.isEmpty { groups.append(Group(title: "", points: [])) }
                groups[groups.count - 1].points.append(String(line.dropFirst(2)))
            }
        }
        groups.removeAll { $0.points.isEmpty }
        guard !groups.isEmpty else { return nil }
        self.version = version; self.day = day; self.headline = headline; self.groups = groups
    }

    /// The same, with the versions that are translated taken from the folder named after the language.
    /// The headings stay English there too: they are the names of the groups.
    public static func load(from directory: URL, language: String) -> [ReleaseNotes] {
        let translated = Dictionary(load(from: directory.appendingPathComponent(language)).map { ($0.version, $0) }) { a, _ in a }
        return load(from: directory).map { translated[$0.version] ?? $0 }
    }

    /// Newest first. Unreadable files are left out.
    public static func load(from directory: URL) -> [ReleaseNotes] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "md" }.compactMap { file in
            (try? String(contentsOf: file, encoding: .utf8)).flatMap {
                ReleaseNotes(version: file.deletingPathExtension().lastPathComponent, markdown: $0)
            }
        }.sorted { $0.version.compare($1.version, options: .numeric) == .orderedDescending }
    }
}
