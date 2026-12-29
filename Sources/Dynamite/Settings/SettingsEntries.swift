import IslandCore
import SwiftUI

/// What the search in the settings can lead to. The titles are the ones on the pages, the spots the names given to their rows.
/// `also` holds other words people would type, in English and German.
@MainActor
enum SettingsEntries {
    nonisolated static func spot(_ feature: Feature, _ setting: String = "") -> String {
        "activity/" + feature.rawValue + (setting.isEmpty ? "" : "/" + setting)
    }
    nonisolated static func durationTitle(_ feature: Feature) -> LocalizedStringResource {
        feature == .clockTimer ? "After pause" : feature == .capsLock ? "Preview for" : "Duration"
    }

    /// Everything there is on this Mac right now, in the order of the pages.
    @PartEntries static func all(features: [Feature], shortcuts: [Feature], raycastHelper: Bool) -> [PartEntry] {
        PartEntry("General", page: "general", also: "app settings, preferences, options, Allgemein, Einstellungen, Optionen")
        PartEntry(.ready(partSay("Open at Login", "Beim Anmelden öffnen")), page: "general", also: "start at login, autostart, launch at startup, start automatically, login items, Anmeldung, automatisch starten, Anmeldeobjekte", spot: "login")
        PartEntry("Show in menu bar", page: "general", also: "menu bar icon, status icon, hide icon, tray, Menüleiste, Symbol ausblenden", spot: "menubar")
        PartEntry("Keep settings on top", page: "general", also: "floating window, always on top, in front, Vordergrund, immer oben, Fenster", spot: "ontop")
        PartEntry("Show activities on", page: "general", also: "display, screen, monitor, external display, which screen, pointer, notch, Bildschirm, Monitor, externer Monitor, Zeiger", spot: "display")
        PartEntry("Pause all activities", page: "general", also: "turn off, disable, stop, mute, do not disturb, resume, quiet, pausieren, anhalten, ausschalten, fortsetzen, Ruhe", spot: "pause")
        PartEntry("Performance test", page: "general", also: "cpu, memory, diagnostics, slow, battery use, log files, debug, 12 hours, Leistungstest, Speicher, Diagnose, langsam, Protokoll, 12 Stunden", spot: "performance")
        PartEntry(.ready(partSay("Show Welcome Again", "Willkommen nochmals zeigen")), page: "general", also: "setup assistant, first start, permissions, introduction, onboarding, Willkommen, Einrichtung, Assistent, Rechte", spot: "welcome")

        PartEntry("Activities", page: "activities", also: "island, notch, popups, notifications, alerts, Aktivitäten, Hinweise, Mitteilungen")
        PartEntry("Preview", page: "activities", also: "try, test, example, macbook, external display, dark background, show on screen, Vorschau, ausprobieren, Beispiel, dunkler Hintergrund", spot: "preview")
        for feature in features { entries(for: feature) }

        PartEntry("Shortcuts", page: "shortcuts", also: "keyboard, hotkeys, hot keys, key combination, Kurzbefehle, Tastenkürzel, Tastatur, Tastenkombination")
        PartEntry("Add shortcut", page: "shortcuts", also: "new shortcut, hotkey, assign key, record, Kurzbefehl hinzufügen, neuer Kurzbefehl, Taste belegen", spot: "shortcut/add")
        for feature in shortcuts {
            PartEntry("\(feature.title) shortcut", page: "shortcuts", also: "hotkey, change shortcut, remove shortcut, Kurzbefehl, Tastenkürzel, Kurzbefehl entfernen", spot: "shortcut/" + feature.rawValue)
        }

        PartEntry("Integrations", page: "integrations", also: "permissions, privacy, access, connections, status, Integrationen, Rechte, Zugriff, Verbindungen")
        PartEntry("Accessibility", page: "integrations", section: "Permissions", also: "permission, allow, access, keyboard, volume keys, Bedienungshilfen, Recht, erlauben, Zugriff, Tastatur", spot: "permission accessibility")
        PartEntry("Focus", page: "integrations", section: "Permissions", also: "full disk access, permission, allow, access, Festplattenvollzugriff, Recht, erlauben, Zugriff, Fokus", spot: "permission focus")
        PartEntry("AirDrop", page: "integrations", section: "Permissions", also: "downloads folder, permission, allow, access, files, Ordner Downloads, Recht, erlauben, Zugriff, Dateien", spot: "permission downloads")
        PartEntry("Connected devices", page: "integrations", also: "bluetooth, headphones, airpods, keyboard, mouse, verbundene Geräte, Kopfhörer, Tastatur, Maus", spot: "devices")
        PartEntry("Wi-Fi", page: "integrations", section: "Current state", also: "wlan, wireless, network status, Netzwerk", spot: "state/wifi")
        PartEntry("Internet", page: "integrations", section: "Current state", also: "online, offline, connection status, network, Verbindung, Netzwerk", spot: "state/internet")
        PartEntry("Focus", page: "integrations", section: "Current state", also: "do not disturb, status, Fokus, Nicht stören", spot: "state/focus")
        PartEntry("Clock", page: "integrations", section: "Current state", also: "timer, status, Uhr", spot: "state/clock")
        PartEntry("Microphone", page: "integrations", section: "Current state", also: "mic, muted, status, Mikrofon, stumm", spot: "state/microphone")
        if raycastHelper {
            PartEntry("Raycast keyboard brightness", page: "integrations", section: "Current state", also: "raycast helper, trust, extension, Raycast-Helfer, Tastaturbeleuchtung, Erweiterung", spot: "state/raycast")
        }
        PartEntry("Permissions and connections", page: "integrations", also: "recheck, check again, refresh, retry, reconnect, not working, neu prüfen, aktualisieren, geht nicht, funktioniert nicht", spot: "recheck")

        PartEntry(.ready(PartTab.about.title), page: "about", also: "about, version, app info, what’s new, changelog, release notes, new features, Über, Was ist neu, Neuerungen")
        PartEntry("Updates", page: "about", also: "check now, new version, upgrade, sparkle, last checked, Aktualisierung, neue Version, jetzt suchen", spot: "updates")
        PartEntry(.ready(partSay("Check Automatically", "Automatisch suchen")), page: "about", also: "automatic updates, auto update, automatische Updates", spot: "updates.automatic")
        PartEntry(.ready(partSay("Download and Install Automatically", "Automatisch laden und installieren")), page: "about", also: "automatic updates, auto update, automatische Updates", spot: "updates.installs")
        PartEntry(.ready(partSay("Privacy", "Datenschutz")), page: "about/privacy", also: "privacy, data, tracking, analytics, network, Datenschutz, Daten, Netzwerk")
        PartEntry(.ready(partSay("Acknowledgements", "Mitwirkende und Lizenzen")), page: "about/credits", also: "licenses, licences, open source, credits, mit, sparkle, Lizenzen, Mitwirkende")
        PartEntry(.ready(partSay("Help and Feedback", "Hilfe und Feedback")), page: "about", also: "support, bug, report a problem, contact, issue, Hilfe, Fehler melden, Problem, Kontakt", spot: "support")
        PartEntry("Website", page: "about", also: "homepage, web page, Webseite", spot: "website")
        PartEntry(.ready(partSay("Source Code", "Quellcode")), page: "about", also: "github, repository, open source, Quellcode", spot: "source")
        PartEntry(.ready(partSay("Quit Dynamite", "Dynamite beenden")), page: "about", also: "quit, exit, close app, stop, end, beenden, schliessen", spot: "quit")
        PartEntry(.ready(partSay("What’s New", "Was ist neu")), page: "about", also: "release notes, changelog, new features, versions, Neuerungen, Versionen", spot: "news")
        PartEntry(.ready(partSay("All Release Notes", "Alle Versionen")), page: "about/releases", also: "what’s new, release notes, changelog, new features, versions, Was ist neu, Neuerungen, alle Versionen")
    }

    /// An activity, then what it unfolds to.
    @PartEntries private static func entries(for feature: Feature) -> [PartEntry] {
        PartEntry(.ready(feature.title), page: "activities", also: words(for: feature), spot: spot(feature))
        if feature.supportsProgressBar { detail(feature, "Show progress bar", "bar", "level, meter, slider, Fortschrittsbalken, Balken, Pegel") }
        switch feature {
        case .airPods: detail(feature, "Show case battery", "case", "charging case, airpods case, case level, Ladecase, Akku des Case")
        case .dateTime: detail(feature, "Show automatically", "schedule", "every hour, hourly, interval, minutes, repeat, reminder, stündlich, Abstand, Minuten, wiederholen, Erinnerung")
        case .internetOffline: detail(feature, "Keep visible while offline", "keep", "always show, stay, no internet, immer zeigen, kein Internet")
        default: []
        }
        if feature != .airDrop {
            detail(feature, durationTitle(feature), "duration", "duration, how long, seconds, time shown, stay visible, hide after, Dauer, wie lange, Sekunden, ausblenden nach")
        }
        switch feature {
        case .brightness:
            detail(feature, "Smooth brightness", "smooth", "animate, fade, gradual, steps, weich, sanft, Stufen")
            detail(feature, "Show Vivid extra-range indicator", "vivid", "xdr, hdr, extra bright, vivid app, extra hell")
            detail(feature, "Hide Vivid’s center indicator", "vividhide", "xdr, hdr, vivid popup, Vivid ausblenden")
        case .internetOffline, .internetOnline:
            detail(feature, "Ping target", "ping", "ip address, server, 9.9.9.9, quad9, dns, connection check, Ping-Ziel, IP-Adresse, Verbindung prüfen")
        case .chargeTarget:
            detail(feature, "Notify at", "threshold", "percent, limit, level, threshold, 80%, charge limit, Prozent, Ladelimit, Schwelle")
            detail(feature, "Fill battery bars at target", "fill", "full bar, 80%, charge limit, battery bar maximum, voller Balken, Ladelimit")
        case .lowBattery, .airPodsLowBattery, .airPodsCaseLowBattery:
            detail(feature, "Notify at", "threshold", "percent, limit, level, threshold, warning, Prozent, Schwelle, Warnung")
        default: []
        }
    }
    private static func detail(_ feature: Feature, _ title: LocalizedStringResource, _ setting: String, _ also: String) -> PartEntry {
        PartEntry(title, page: "activities", section: .ready(feature.title), also: also, spot: spot(feature, setting))
    }

    private static func words(for feature: Feature) -> String {
        switch feature {
        case .volume: "sound, audio, loudness, speaker, volume keys, headphones, Lautstärke, Ton, Lautsprecher"
        case .microphoneMute: "mic, muted, input, Mikrofon, stumm, Eingang"
        case .brightness: "display, screen, light, brightness keys, external monitor, Helligkeit, Bildschirm, hell, dunkel"
        case .keyboardBrightness: "backlight, keyboard light, keys, raycast, Tastaturbeleuchtung, Tastenlicht"
        case .battery: "charge, percent, power, level, Batterie, Akku, Ladestand, Prozent"
        case .charging: "plugged in, charger, magsafe, power adapter, Laden, Ladegerät, Netzteil"
        case .powerDisconnected: "unplugged, charger removed, on battery, ausgesteckt, Batteriebetrieb, Netzteil"
        case .chargeTarget: "charge limit, fully charged, 80%, battery health, Ladeziel, Ladelimit, voll geladen"
        case .lowBattery: "empty, warning, red, almost empty, Batterie schwach, leer, Warnung, fast leer"
        case .lowPowerMode: "energy saver, power saving, yellow, Stromsparmodus, Energie sparen"
        case .capsLock: "capital letters, shift lock, keyboard, Feststelltaste, Grossbuchstaben"
        case .hotspot: "tethering, iphone, personal hotspot, mobile data, Persönlicher Hotspot, mobile Daten"
        case .wifi: "wlan, wireless, network, Netzwerk"
        case .internetOffline: "no internet, connection lost, disconnected, kein Internet, Verbindung verloren, getrennt"
        case .internetOnline: "internet back, connected, reconnected, Internet wieder da, verbunden"
        case .bluetooth: "headphones, device, mouse, keyboard, connection, Kopfhörer, Gerät, Maus, Tastatur, Verbindung"
        case .airPods: "earbuds, headphones, charge, Ohrhörer, Kopfhörer, Batterie, Akku"
        case .airPodsLowBattery: "earbuds, headphones, warning, empty, Ohrhörer, Warnung, leer"
        case .airPodsCaseLowBattery: "charging case, warning, empty, Ladecase, Warnung, leer"
        case .focus: "do not disturb, dnd, sleep, work, Fokus, Nicht stören, Schlafen, Arbeit"
        case .clockTimer: "countdown, alarm, stopwatch, timer controls, Uhr, Wecker, Stoppuhr"
        case .dateTime: "clock, calendar, hour, today, day, Datum, Uhrzeit, Kalender, heute, Tag"
        case .airDrop: "received files, sharing, downloads, transfer, empfangene Dateien, teilen, Übertragung"
        }
    }
}
