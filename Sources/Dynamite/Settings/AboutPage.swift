import IslandCore
import MacAppUpdates
import SwiftUI

/// Dynamite's texts, links and versions for the About page all the apps share.
struct AboutPage: View {
    @ObservedObject var updater: NativeUpdater
    let page: String
    @StateObject private var content = Content()

    var body: some View { PartAbout(content.app, page: page, updates: updates) }

    private var updates: PartUpdates {
        PartUpdates(lastChecked: updater.lastChecked, problem: updater.status.isEmpty ? nil : updater.status,
                    isChecking: updater.isConfigured && !updater.canCheck,
                    automatic: Binding(get: { updater.automaticallyChecks }, set: { if updater.isConfigured { updater.automaticallyChecks = $0 } }),
                    installs: Binding(get: { updater.automaticallyInstalls }, set: { if updater.isConfigured { updater.automaticallyInstalls = $0 } }),
                    check: updater.checkForUpdates)
    }

    /// Read once, when About is opened.
    @MainActor private final class Content: ObservableObject {
        let app = PartApp(
            name: "Dynamite", icon: Image(nsImage: NSApp.applicationIconImage),
            glow: [Color(red: 0.98, green: 0.70, blue: 0.46), Color(red: 0.86, green: 0.45, blue: 0.36)],
            privacy: [
                .init("On this Mac", "Dynamite has no account, no analytics and no tracking. Your settings stay on this Mac, and so do the files of a performance test."),
                .init("On the network", "While Internet offline or online is on, it pings 9.9.9.9 (Quad9), or the address you enter, to notice when the connection drops. It asks GitHub for new versions when you check, or by itself if you turn on Check Automatically. Only then it also looks for notices on nsbmedia.ch when you open the settings or the menu, once a day at most. The server sees your IP address and the name of the file, and nothing about you or your Mac."),
                .init("What it reads", "It reacts to the volume, brightness, keyboard light and Caps Lock keys, and doesn’t see what you type. It checks whether the microphone is muted and never records sound. With your permission it reads the current Focus, and looks in Downloads for files that arrive by AirDrop.")
            ],
            policy: URL(string: "https://nsbmedia.ch/datenschutz/dynamite"),
            credits: [
                .init("Sparkle", "Finds and installs updates.", terms: "MIT License", url: URL(string: "https://sparkle-project.org"), licence: licence("Sparkle-LICENSE")),
                .init("Dynamite", "This app.", terms: "WTFPL, version 2", url: URL(string: "https://github.com/the-shoemaker/Dynamite"), licence: licence("Dynamite-LICENSE"))
            ],
            releases: releases(),
            support: URL(string: "https://github.com/the-shoemaker/Dynamite/issues"), website: URL(string: "https://nsbmedia.ch/apps/dynamite"),
            source: URL(string: "https://github.com/the-shoemaker/Dynamite"))

        private static func licence(_ file: String) -> String {
            Bundle.main.url(forResource: file, withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
                ?? String(localized: "The license text is missing from this build.")
        }
        private static func releases() -> [PartApp.Release] {
            guard let folder = Bundle.main.resourceURL?.appendingPathComponent("ReleaseNotes") else { return [] }
            return ReleaseNotes.load(from: folder, language: AppScreenWords.language).map { notes in
                func points(_ title: String) -> [String] { notes.groups.filter { $0.title == title }.flatMap(\.points) }
                let day = notes.day.map { day in
                    String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
                        + (day.hour.map { String(format: " %02d:%02d", $0, day.minute ?? 0) } ?? "")
                }
                return PartApp.Release(notes.version, day: day, headline: notes.headline ?? "Dynamite \(notes.version)",
                                       new: points("New"), better: points("Better") + points(""), fixed: points("Fixed"))
            }
        }
    }
}
