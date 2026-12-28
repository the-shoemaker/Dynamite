import Foundation

/// The names of the buttons in Apple's Clock app and its alerts. Accessibility gives them in the language of the system,
/// so they are looked up in Apple's own translations. No word stands for two of these buttons in any language.
public enum ClockWords {
    public enum Button: String, CaseIterable, Sendable {
        case pause = "Pause", resume = "Resume", start = "Start", stop = "Stop", `repeat` = "Repeat"
        fileprivate var place: (file: String, key: String) {
            switch self {
            case .pause: return (ClockWords.app, "PAUSE_TIMER")
            case .resume: return (ClockWords.app, "RESUME_TIMER")
            case .start: return (ClockWords.app, "START_TIMER")
            case .stop: return (ClockWords.alerts, "TIMER_STOP_ACTION")
            case .repeat: return (ClockWords.alerts, "TIMER_REPEAT_ACTION")
            }
        }
    }
    private static let app = "/System/Applications/Clock.app/Contents/Resources/Localizable.loctable"
    private static let alerts = "/System/Library/PrivateFrameworks/MobileTimer.framework/Versions/A/Resources/Localizable.loctable"
    private static let names = "/System/Applications/Clock.app/Contents/Resources/InfoPlist.loctable"

    // Read once, when a timer is first looked at. The English words always count.
    private static let buttons: [String: Button] = {
        var words: [String: Button] = [:]
        var tables: [String: [String: [String: Any]]] = [:]
        for button in Button.allCases {
            let place = button.place
            let table = tables[place.file] ?? load(place.file)
            tables[place.file] = table
            for case let word as String in table.values.compactMap({ $0[place.key] }) { words[word.lowercased()] = button }
        }
        for button in Button.allCases { words[button.rawValue.lowercased()] = button }
        return words
    }()
    private static let appNames: Set<String> = Set(load(names).values.compactMap { ($0["CFBundleDisplayName"] as? String)?.lowercased() } + ["clock"])

    public static func button(_ text: String) -> Button? {
        buttons[text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()]
    }
    /// Whether an alert says it comes from Clock.
    public static func isClock(_ name: String) -> Bool {
        appNames.contains(name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }
    private static func load(_ path: String) -> [String: [String: Any]] {
        guard let data = FileManager.default.contents(atPath: path),
              let all = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return [:] }
        return all.compactMapValues { $0 as? [String: Any] }
    }
}
