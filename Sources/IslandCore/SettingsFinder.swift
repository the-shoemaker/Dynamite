import Foundation

public enum SettingsPage: String, CaseIterable, Identifiable, Sendable {
    case general, activities, shortcuts, integrations, about
    public var id: Self { self }
    public var title: String { rawValue.capitalized }
    public var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .activities: return "waveform.path"
        case .shortcuts: return "command"
        case .integrations: return "square.stack.3d.up"
        case .about: return "info.circle"
        }
    }
}

/// One thing the search in Settings can lead to: a page, or a single setting on it.
public struct SettingsEntry: Identifiable, Equatable, Sendable {
    public let title: String
    public let page: SettingsPage
    /// The activity it belongs to, which has to be unfolded first.
    public let feature: Feature?
    /// The name its row has in the view. Nil for a whole page.
    public let spot: String?
    /// Other words for it, each a phrase of its own.
    let also: [String]
    public var id: String { page.rawValue + "/" + (spot ?? "") }
    public var place: String { spot == nil ? "" : feature.map { spot == Self.spot($0) ? page.title : $0.title } ?? page.title }

    public static func spot(_ feature: Feature, _ setting: String = "") -> String {
        "activity/" + feature.rawValue + (setting.isEmpty ? "" : "/" + setting)
    }

    /// Everything there is on this Mac right now, in the order of the pages.
    /// The titles are the ones on the pages, the spots the names given to their rows.
    public static func all(features: [Feature], shortcuts: [Feature], raycastHelper: Bool) -> [SettingsEntry] {
        var all: [SettingsEntry] = []
        func words(_ text: String) -> [String] {
            text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        func page(_ page: SettingsPage, _ also: String) {
            all.append(SettingsEntry(title: page.title, page: page, feature: nil, spot: nil, also: words(also)))
        }
        func add(_ page: SettingsPage, _ title: String, _ spot: String, _ also: String) {
            all.append(SettingsEntry(title: title, page: page, feature: nil, spot: spot, also: words(also)))
        }
        func add(_ feature: Feature, _ title: String, _ setting: String, _ also: String) {
            all.append(SettingsEntry(title: title, page: .activities, feature: feature, spot: spot(feature, setting), also: words(also)))
        }

        page(.general, "app settings, preferences, options")
        add(.general, "Open at login", "login", "start at login, autostart, launch at startup, start automatically, login items")
        add(.general, "Show in menu bar", "menubar", "menu bar icon, status icon, hide icon, tray")
        add(.general, "Keep settings on top", "ontop", "floating window, always on top, in front")
        add(.general, "Show Welcome Again", "welcome", "setup assistant, first start, permissions, introduction, onboarding")
        add(.general, "Show activities on", "display", "display, screen, monitor, external display, which screen, pointer, notch")
        add(.general, "Pause all activities", "pause", "turn off, disable, stop, mute, do not disturb, resume, quiet")
        add(.general, "Performance test", "performance", "cpu, memory, diagnostics, slow, battery use, log files, debug, 12 hours")

        page(.activities, "island, notch, popups, notifications, alerts")
        add(.activities, "Preview", "preview", "try, test, example, macbook, external display, dark background, show on screen")
        for feature in features {
            add(feature, feature.title, "", also(for: feature))
            if feature.supportsProgressBar { add(feature, "Show progress bar", "bar", "level, meter, slider") }
            if feature != .airDrop {
                add(feature, feature == .clockTimer ? "After pause" : feature == .capsLock ? "Preview for" : "Duration", "duration", "duration, how long, seconds, time shown, stay visible, hide after")
            }
            switch feature {
            case .airPods: add(feature, "Show case battery", "case", "charging case, airpods case, case level")
            case .dateTime: add(feature, "Show automatically", "schedule", "every hour, hourly, interval, minutes, repeat, reminder")
            case .internetOffline:
                add(feature, "Keep visible while offline", "keep", "always show, stay, no internet")
                add(feature, "Ping target", "ping", "ip address, server, 9.9.9.9, quad9, dns, connection check")
            case .internetOnline: add(feature, "Ping target", "ping", "ip address, server, 9.9.9.9, quad9, dns, connection check")
            case .brightness:
                add(feature, "Smooth brightness", "smooth", "animate, fade, gradual, steps")
                add(feature, "Show Vivid extra-range indicator", "vivid", "xdr, hdr, extra bright, vivid app")
                add(feature, "Hide Vivid’s center indicator", "vividhide", "xdr, hdr, vivid popup")
            case .chargeTarget:
                add(feature, "Notify at", "threshold", "percent, limit, level, threshold, 80%, charge limit")
                add(feature, "Fill battery bars at target", "fill", "full bar, 80%, charge limit, battery bar maximum")
            case .lowBattery, .airPodsLowBattery, .airPodsCaseLowBattery:
                add(feature, "Notify at", "threshold", "percent, limit, level, threshold, warning")
            default: break
            }
        }

        page(.shortcuts, "keyboard, hotkeys, hot keys, key combination")
        add(.shortcuts, "Add shortcut", "shortcut/add", "new shortcut, hotkey, assign key, record")
        for feature in shortcuts { add(.shortcuts, feature.title + " shortcut", "shortcut/" + feature.rawValue, "hotkey, change shortcut, remove shortcut") }

        page(.integrations, "permissions, privacy, access, connections, status")
        add(.integrations, "Accessibility", "accessibility", "permission, allow, access, keyboard, volume keys")
        add(.integrations, "Full Disk Access", "fulldisk", "permission, allow, access, focus")
        add(.integrations, "Downloads folder", "downloads", "permission, allow, access, airdrop, files")
        add(.integrations, "Connected devices", "devices", "bluetooth, headphones, airpods, keyboard, mouse")
        add(.integrations, "Wi-Fi", "state/wifi", "wlan, wireless, network status")
        add(.integrations, "Internet", "state/internet", "online, offline, connection status, network")
        add(.integrations, "Focus", "state/focus", "do not disturb, status")
        add(.integrations, "Clock", "state/clock", "timer, status")
        add(.integrations, "Microphone", "state/microphone", "mic, muted, status")
        if raycastHelper { add(.integrations, "Raycast helper", "state/raycast", "keyboard brightness, trust, extension") }
        add(.integrations, "Recheck permissions and connections", "recheck", "refresh, retry, reconnect, not working")

        page(.about, "version, app info, what’s new, changelog")
        add(.about, "Updates", "about/updates", "check now, new version, upgrade, sparkle, last checked")
        add(.about, "Check automatically", "about/check", "automatic updates, auto update")
        add(.about, "Download and install automatically", "about/install", "automatic updates, auto update")
        add(.about, "Privacy", "about/privacy", "data, tracking, analytics, network")
        add(.about, "Acknowledgements", "about/licenses", "licenses, licences, open source, credits, mit, sparkle")
        add(.about, "Help and Feedback", "about/help", "support, bug, report a problem, contact, issue")
        add(.about, "Website", "about/website", "homepage, web page")
        add(.about, "Source Code", "about/source", "github, repository, open source")
        add(.about, "Quit Dynamite", "about/quit", "exit, close app, stop, end")
        add(.about, "What’s New", "about/news", "release notes, changelog, new features, versions")
        return all
    }

    private static func also(for feature: Feature) -> String {
        switch feature {
        case .volume: return "sound, audio, loudness, speaker, volume keys, headphones"
        case .microphoneMute: return "mic, muted, input"
        case .brightness: return "display, screen, light, brightness keys, external monitor"
        case .keyboardBrightness: return "backlight, keyboard light, keys, raycast"
        case .battery: return "charge, percent, power, level"
        case .charging: return "plugged in, charger, magsafe, power adapter"
        case .powerDisconnected: return "unplugged, charger removed, on battery"
        case .chargeTarget: return "charge limit, fully charged, 80%, battery health"
        case .lowBattery: return "empty, warning, red, almost empty"
        case .lowPowerMode: return "energy saver, power saving, yellow"
        case .capsLock: return "capital letters, shift lock, keyboard"
        case .hotspot: return "tethering, iphone, personal hotspot, mobile data"
        case .wifi: return "wlan, wireless, network"
        case .internetOffline: return "no internet, connection lost, disconnected"
        case .internetOnline: return "internet back, connected, reconnected"
        case .bluetooth: return "headphones, device, mouse, keyboard, connection"
        case .airPods: return "earbuds, headphones, charge"
        case .airPodsLowBattery: return "earbuds, headphones, warning, empty"
        case .airPodsCaseLowBattery: return "charging case, warning, empty"
        case .focus: return "do not disturb, dnd, sleep, work"
        case .clockTimer: return "countdown, alarm, stopwatch, timer controls"
        case .dateTime: return "clock, calendar, hour, today, day"
        case .airDrop: return "received files, sharing, downloads, transfer"
        }
    }
}

public struct SettingsHit: Identifiable, Equatable, Sendable {
    public let entry: SettingsEntry
    let score: Double
    public var id: String { entry.id }

    public static func find(_ text: String, in entries: [SettingsEntry]) -> [SettingsHit] {
        let asked = SearchWords(text)
        // "how do I turn off the …" is about the rest of it.
        let rest = asked.all.filter { !fillers.contains($0) }
        let words = Array((rest.isEmpty ? asked.all : rest).prefix(8))
        guard !words.isEmpty else { return [] }
        func hits(typos: Bool) -> [SettingsHit] { entries.compactMap { hit($0, words, whole: asked.joined, typos: typos) } }
        // Only when nothing is spelled like that: what comes close.
        let exact = hits(typos: false)
        let found = exact.isEmpty ? hits(typos: true) : exact
        // Equal ones stay in the order of the pages.
        let ranked = found.enumerated().sorted { $0.element.score != $1.element.score ? $0.element.score > $1.element.score : $0.offset < $1.offset }.map(\.element)
        // What only just fits says little next to one that clearly does.
        guard let best = ranked.first?.score else { return [] }
        return Array(ranked.filter { $0.score > best * 0.34 }.prefix(24))
    }

    private static let fillers: Set<String> = ["a", "an", "the", "my", "i", "do", "to", "of", "for", "in", "on", "is", "how", "can", "turn", "set", "setting", "settings", "change", "enable", "disable", "off"]

    private static func hit(_ entry: SettingsEntry, _ words: [String], whole: String, typos: Bool) -> SettingsHit? {
        let title = SearchWords(entry.title), also = entry.also.map(SearchWords.init), around = SearchWords(entry.place)
        var score = 0.0, direct = false
        for word in words {
            let own = max(title.match(word, typos: typos) * 10, (also.map { $0.match(word, typos: typos) }.max() ?? 0) * 7.5)
            let best = max(own, around.match(word, typos: typos) * 4)
            guard best > 0 else { return nil }
            score += best
            if own > 0 { direct = true }
        }
        // What belongs to an activity isn't about its name: the activity is.
        guard direct else { return nil }
        score /= Double(words.count)
        if title.joined.hasPrefix(whole) { score += title.joined == whole ? 8 : 4 }
        if also.contains(where: { $0.joined == whole }) { score += 5 }
        // The activity itself, then the page, come before the details in them.
        if entry.spot == nil { score += 1.5 } else if let feature = entry.feature, entry.spot == SettingsEntry.spot(feature) { score += 1 }
        return SettingsHit(entry: entry, score: score)
    }
}

/// A text as its words, small and without accents.
struct SearchWords {
    let all: [String]
    var joined: String { all.joined(separator: " ") }
    init(_ text: String) {
        all = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "’", with: "").replacingOccurrences(of: "'", with: "")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// How well a word being typed fits: 1 is the word itself.
    func match(_ word: String, typos: Bool) -> Double {
        var best = 0.0
        for (i, one) in all.enumerated() {
            if one == word { return 1 }
            if one.hasPrefix(word) { best = max(best, 0.7 + 0.25 * Double(word.count) / Double(one.count)) }
            // "wifi" for Wi-Fi.
            else if i + 1 < all.count, word.count > 3, (one + all[i + 1]).hasPrefix(word) { best = max(best, 0.85) }
            else if word.count >= 4, one.contains(word) { best = max(best, 0.5) }
            // "timers" finds "timer".
            else if one.count >= 4, word.hasPrefix(one), word.count - one.count <= 3 { best = max(best, 0.7) }
            else if typos, word.count >= 4 {
                let typed = Array(word.prefix(24)), part = Array(one.prefix(typed.count + 1)), most = word.count >= 8 ? 2 : 1
                let off = min(Self.distance(typed, part), Self.distance(typed, Array(part.prefix(typed.count))))
                if off <= most { best = max(best, 0.6 - 0.12 * Double(off)) }
            }
        }
        return best
    }

    /// Letters to change, add, leave out or swap.
    static func distance(_ a: [Character], _ b: [Character]) -> Int {
        guard !a.isEmpty, !b.isEmpty else { return max(a.count, b.count) }
        var rows = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { rows[i][0] = i }
        for j in 0...b.count { rows[0][j] = j }
        for i in 1...a.count {
            for j in 1...b.count {
                rows[i][j] = min(rows[i - 1][j] + 1, rows[i][j - 1] + 1, rows[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { rows[i][j] = min(rows[i][j], rows[i - 2][j - 2] + 1) }
            }
        }
        return rows[a.count][b.count]
    }
}
