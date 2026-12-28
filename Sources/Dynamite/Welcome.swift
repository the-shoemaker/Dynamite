import AppKit
import MacAppUpdates
import SwiftUI

/// What Dynamite says in the shared welcome, permission, update and news screens (AppScreens.swift).
extension AppScreensAbout {
    @MainActor static func dynamite(updater: NativeUpdater) -> AppScreensAbout {
        var about = AppScreensAbout(id: "dynamite", name: "Dynamite", icon: Image(nsImage: NSApp.applicationIconImage),
            line: String(localized: "Volume, battery, Focus and more in your Mac’s notch, or in a small pill on other displays."),
            points: [
                .init("speaker.wave.2.fill", String(localized: "See what just changed"), String(localized: "Volume, brightness, Wi-Fi and Bluetooth show up for a moment and leave again.")),
                .init("battery.25percent", String(localized: "Notice a low battery in time"), String(localized: "Your Mac, your AirPods and their case each have their own warning.")),
                .init("timer", String(localized: "Keep an eye on timers"), String(localized: "See a running Clock timer, and pause or stop it right there."))
            ],
            permissions: [
                .accessibility(reason: String(localized: "Lets Dynamite react to the volume and brightness keys and Caps Lock, and control timers.")),
                .focus, .downloads
            ],
            update: { updater.checkForUpdates() }, mayFetch: { updater.automaticallyChecks },
            // The settings can stay on top and would cover it otherwise.
            level: .floating)
        // A build without a feed can't look for updates, so the welcome doesn't ask about it.
        if updater.isConfigured { about.automaticUpdates = ({ updater.automaticallyChecks }, { updater.automaticallyChecks = $0 }) }
        return about
    }
}

private extension AppPermission {
    /// macOS has no question of its own for Full Disk Access, only the switch in System Settings.
    static let focus = AppPermission(id: "focus", symbol: "moon", title: String(localized: "Focus"),
        reason: String(localized: "Shows when a Focus turns on or off. macOS calls this Full Disk Access, which also covers other files."),
        isOptional: true, pane: "Privacy_AllFiles",
        status: {
            await Task.detached(priority: .utility) {
                let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/DoNotDisturb/DB/Assertions.json")
                do { _ = try Data(contentsOf: file) }
                catch let error as CocoaError where error.code == .fileReadNoPermission { return AppPermissionStatus.notAsked }
                catch {} // Not there yet: no Focus was ever used, and access isn't what's missing.
                return .allowed
            }.value
        },
        request: {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") { NSWorkspace.shared.open(url) }
        })

    /// Looking into Downloads is what makes macOS ask, so that waits until the button is pressed or the AirDrop activity has looked there.
    static let downloads = AppPermission(id: "downloads", symbol: "folder", title: String(localized: "AirDrop"),
        reason: String(localized: "Shows files that arrive by AirDrop. They land in Downloads, and Dynamite doesn’t read what’s in them."),
        isOptional: true, pane: "Privacy_FilesAndFolders",
        status: {
            guard UserDefaults.standard.bool(forKey: "setup.downloadsCheckRequested") else { return .notAsked }
            return await canOpenDownloads() ? .allowed : .denied
        },
        request: {
            UserDefaults.standard.set(true, forKey: "setup.downloadsCheckRequested")
            _ = await canOpenDownloads()
        })

    /// Off the main thread: opening the folder waits for the answer to macOS's question.
    private static func canOpenDownloads() async -> Bool {
        await Task.detached(priority: .utility) {
            guard let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return false }
            let descriptor = open(folder.path, O_RDONLY | O_DIRECTORY)
            guard descriptor >= 0 else { return false }
            close(descriptor)
            return true
        }.value
    }
}
