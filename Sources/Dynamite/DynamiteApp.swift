import AppKit
import SwiftUI
import IslandCore
import Combine
import ApplicationServices

@main
struct DynamiteApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene {
        Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .appInfo) { Button("About Dynamite") { delegate.showAbout() } }
                CommandGroup(replacing: .appSettings) {
                    Button("Settings") { delegate.showSettings() }
                        .keyboardShortcut(",", modifiers: .command)
                }
            }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel()
    private var modelStarted = false
    private let notchMenu = NotchMenuMonitor()
    private var statusItem: NSStatusItem?
    private var settings: PartWindow?
    private lazy var nav = PartNav(start: "general") { [model] in
        let features = model.availableFeatures
        return SettingsEntries.all(features: features, shortcuts: features.filter { model.settings.preferences.activityShortcuts[$0.rawValue] != nil },
                                   raycastHelper: model.raycastHelperStatus != .absent)
    }
    /// Welcome, permissions, and update notices or news from the server.
    private lazy var screens = AppScreens(about: .dynamite(updater: model.updater))
    private var preferencesSubscription: AnyCancellable?
    private var statusMenuPending: UUID?
    private var statusMenuCancellationMonitors: [Any] = []
    private var statusMenuActivationObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if CommandLine.arguments.contains("--benchmark-motion") {
            PreviewRenderer.benchmarkMotion(legacy: CommandLine.arguments.contains("--legacy-rendering"),
                external: CommandLine.arguments.contains("--external")) { NSApp.terminate(nil) }
            return
        }
        if CommandLine.arguments.contains("--verify-card-motion") {
            PreviewRenderer.verifyCardMotion { passed in exit(passed ? 0 : 1) }
            return
        }
        if CommandLine.arguments.contains("--verify-promotion") {
            PreviewRenderer.verifyPromotion { passed in exit(passed ? 0 : 1) }
            return
        }
        if CommandLine.arguments.contains("--verify-routing") {
            PreviewRenderer.verifyRouting { passed in exit(passed ? 0 : 1) }
            return
        }
        if CommandLine.arguments.contains("--verify-interruption") {
            PreviewRenderer.verifyInterruption { passed in exit(passed ? 0 : 1) }
            return
        }
        if CommandLine.arguments.contains("--verify-persistence") {
            PreviewRenderer.verifyPersistence { passed in exit(passed ? 0 : 1) }
            return
        }
        if CommandLine.arguments.contains("--trace-brightness") {
            MediaKeyMonitor.traceBrightness { NSApp.terminate(nil) }
            return
        }
        if CommandLine.arguments.contains("--verify-input") {
            model.mediaKeys.verifyResponsiveness { NSApp.terminate(nil) }
            return
        }
        if CommandLine.arguments.contains("--verify-motion") {
            PreviewRenderer.verifyMotion { NSApp.terminate(nil) }
            return
        }
        if let output = CommandLine.arguments.first(where: { $0.hasPrefix("--render-previews=") }) {
            do { try PreviewRenderer.render(to: String(output.dropFirst("--render-previews=".count))) }
            catch { fputs("Preview rendering failed: \(error)\n", stderr) }
            NSApp.terminate(nil)
            return
        }
        if CommandLine.arguments.contains("--diagnostics") {
            printDiagnostics()
            NSApp.terminate(nil)
            return
        }
        updateMenuVisibility(model.settings.preferences.showMenuBarIcon)
        preferencesSubscription = model.settings.$preferences.sink { [weak self] preferences in
            self?.updateMenuVisibility(preferences.showMenuBarIcon)
            self?.settings?.window?.level = preferences.keepSettingsOnTop ? .floating : .normal
        }
        notchMenu.makeMenu = { [weak self] completion in
            guard let self else { completion(NSMenu()); return }
            self.prepareMenu(completion: completion)
        }
        notchMenu.activityContains = { [weak self] point in self?.model.island.containsActivity(at: point) ?? false }
        notchMenu.start()
        // Before the welcome, which asks whether it may look for updates by itself.
        model.updater.start()
        screens.start(isNewUser: !UserDefaults.standard.bool(forKey: "hasLaunched")) { [weak self] in self?.finishWelcome() }
        // The activities wait for the end of the welcome, because they make macOS ask for access.
        if screens.screen == nil {
            UserDefaults.standard.set(true, forKey: "hasLaunched")
            startModelIfNeeded()
            if CommandLine.arguments.contains("--setup") { screens.show(.welcome) }
            else if CommandLine.arguments.contains("--settings") { showSettings() }
        }
        if let argument = CommandLine.arguments.first(where: { $0.hasPrefix("--preview=") }),
           let feature = Feature(rawValue: String(argument.dropFirst("--preview=".count))) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.model.preview(feature) }
        }
    }
    private func updateMenuVisibility(_ visible: Bool) {
        if visible && statusItem == nil { setupMenu() }
        else if !visible, let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }
    private func printDiagnostics() {
        let monitor = MediaKeyMonitor()
        monitor.start()
        let result: [String: Any] = [
            "accessibility": AXIsProcessTrusted(),
            "eventTap": monitor.active,
            "audio": AudioController().diagnostics(),
            "vividRunning": VividBridge.isRunning(),
            "airPods": AirPodsBattery.diagnostics(),
            "screens": NSScreen.screens.map { screen -> [String: Any] in
                let geometry = IslandController.geometry(for: screen)
                return ["name": screen.localizedName, "height": geometry.height,
                        "notchWidth": geometry.notchWidth, "topGap": geometry.topGap,
                        "vividBoost": BrightnessController().snapshot(displayID: screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32 ?? 0, vivid: true)?.isBoosted ?? false]
            }
        ]
        if let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]),
           let text = String(data: data, encoding: .utf8) { print(text) }
        monitor.stop()
    }
    private func setupMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem?.button?.image = MenuBarIcon.make()
        statusItem?.button?.image?.isTemplate = true
        statusItem?.button?.target = self
        statusItem?.button?.action = #selector(statusMenuClicked(_:))
        statusItem?.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }
    @objc private func statusMenuClicked(_ sender: NSStatusBarButton) {
        guard statusMenuPending == nil else { return }
        let token = UUID()
        statusMenuPending = token
        let events: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in self?.cancelPendingStatusMenu() }) {
            statusMenuCancellationMonitors.append(monitor)
        }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            self?.cancelPendingStatusMenu()
            return event
        }) { statusMenuCancellationMonitors.append(monitor) }
        statusMenuActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
            MainActor.assumeIsolated { self?.cancelPendingStatusMenu() }
        }
        prepareMenu { [weak self, weak sender] menu in
            guard let self, self.statusMenuPending == token else { return }
            self.cancelPendingStatusMenu()
            guard let sender, self.statusItem?.button === sender else { return }
            sender.highlight(true)
            defer { sender.highlight(false) }
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.minY - 2), in: sender)
        }
    }
    private func cancelPendingStatusMenu() {
        statusMenuPending = nil
        statusMenuCancellationMonitors.forEach { NSEvent.removeMonitor($0) }
        statusMenuCancellationMonitors.removeAll()
        if let observer = statusMenuActivationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        statusMenuActivationObserver = nil
    }
    private func prepareMenu(completion: @escaping (NSMenu) -> Void) {
        model.clock.menuReading { [weak self] timer in
            guard let self else { completion(NSMenu()); return }
            completion(self.makeMenu(clockTimer: timer))
        }
    }
    private func makeMenu(clockTimer: ClockReading?) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: String(localized: "Dynamite settings"), action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: String(localized: "Check for updates…"), action: #selector(checkForUpdates), keyEquivalent: "").target = self
        menu.addItem(withTitle: String(localized: "Preview island"), action: #selector(preview), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Pause island"), action: #selector(togglePause), keyEquivalent: "").target = self
        menu.addItem(.separator())
        if let timer = clockTimer {
            let toggle = menu.addItem(withTitle: timer.paused ? String(localized: "Resume Clock timer") : String(localized: "Pause Clock timer"), action: #selector(toggleClockTimer(_:)), keyEquivalent: "")
            toggle.target = self
            toggle.representedObject = timer
            let cancel = menu.addItem(withTitle: String(localized: "Cancel Clock timer"), action: #selector(cancelClockTimer(_:)), keyEquivalent: "")
            cancel.target = self
            cancel.representedObject = timer
            menu.addItem(.separator())
        }
        menu.addItem(withTitle: String(localized: "Quit Dynamite"), action: #selector(quit), keyEquivalent: "q").target = self
        menu.delegate = self
        return menu
    }
    private func startModelIfNeeded() {
        guard !modelStarted else { return }
        modelStarted = true
        model.start()
    }
    private func finishWelcome() {
        UserDefaults.standard.set(true, forKey: "hasLaunched")
        startModelIfNeeded()
        showSettings()
    }
    func showAbout() { openSettings("about") }
    @objc func showSettings() { openSettings(nil) }
    private func openSettings(_ page: String?) {
        guard modelStarted else { NSApp.activate(ignoringOtherApps: true); return }
        let settings = settings ?? makeSettings()
        self.settings = settings
        model.refreshConnections()
        settings.show(page)
        settings.window?.level = model.settings.preferences.keepSettingsOnTop ? .floating : .normal
        screens.check()
    }
    private func makeSettings() -> PartWindow {
        let made = PartWindow(title: String(localized: "Dynamite Settings"), nav: nav) { [weak self, model, nav, permissions = screens.about.permissions] in
            SettingsPages(model: model, nav: nav, permissions: permissions) { self?.screens.show(.welcome) }
        }
        // Closed, the window and its views go away, so that nothing is drawn while the app idles.
        made.closed = { [weak self, weak made] in
            DispatchQueue.main.async {
                made?.window?.contentView = nil
                if self?.settings === made { self?.settings = nil }
            }
        }
        return made
    }
    @objc private func toggleClockTimer(_ sender: NSMenuItem) {
        guard let expected = sender.representedObject as? ClockReading else { return }
        model.clock.togglePauseFromMenu(expected)
    }
    @objc private func cancelClockTimer(_ sender: NSMenuItem) {
        guard let expected = sender.representedObject as? ClockReading else { return }
        model.clock.cancelFromMenu(expected)
    }
    @objc private func checkForUpdates() { model.updater.checkForUpdates() }
    @objc private func preview() { model.preview(.volume) }
    @objc private func togglePause() { model.settings.preferences.paused.toggle() }
    @objc private func quit() { NSApp.terminate(nil) }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }
    func applicationWillTerminate(_ notification: Notification) {
        cancelPendingStatusMenu()
        notchMenu.stop()
        // Read-only render/verification modes must not flush an old preference
        // snapshot over settings edited in a concurrently running app.
        if modelStarted { model.stop() }
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) {
        menu.items.first(where: { $0.action == #selector(togglePause) })?.title =
            model.settings.preferences.paused ? String(localized: "Resume island") : String(localized: "Pause island")
    }
    /// Once the menu is gone, so nothing opens on top of it.
    func menuDidClose(_ menu: NSMenu) {
        DispatchQueue.main.async { [weak self] in self?.screens.check() }
    }
}
