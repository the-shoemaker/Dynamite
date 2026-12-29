import SwiftUI
import UserNotifications

// Welcome, permissions, "please update" and big news: the same screens in every app, on Mac, iPhone and iPad.
// Part of AppParts: change it there, never inside an app.
// How to use it, and when to show what: references/app-screens.md in the skill apple-release. Needs macOS 14 or iOS 17.
//
//     let screens = AppScreens(about: .init(
//         id: "elyxar", name: "Elyxar", icon: Image(nsImage: NSApp.applicationIconImage),
//         line: "Lyrics for whatever is playing, in any app.",
//         points: [.init("music.note.list", "Works with any player", "Spotify, Apple Music, a browser tab.")],
//         permissions: [.accessibility(reason: "Lets Elyxar press play and pause for you.")],
//         update: { updater.checkForUpdates() },
//         automaticUpdates: ({ updater.automatic }, { updater.automatic = $0 })))    // Mac: the welcome asks about it
// An app that is also on the iPhone sets that last one afterwards, inside #if os(macOS): about.automaticUpdates = (…). An iPhone has no updater of its own.
//     screens.start(isNewUser: !usedBefore)   // once, when the app has finished launching
//     screens.check()                         // when the user opens the app or its window
//
// iPhone and iPad also need `.appScreens(screens)` on the root view, and on every sheet that can be open while a message comes, such as the settings. On the Mac the screens open in a window of their own.

// MARK: - What the app says about itself

struct AppScreenPoint: Identifiable {
    let symbol: String, title: String, text: String
    var id: String { title }
    init(_ symbol: String, _ title: String, _ text: String) { self.symbol = symbol; self.title = title; self.text = text }
}

enum AppPermissionStatus: Sendable { case notAsked, allowed, denied, needsRestart }

/// One permission. The app brings its own `status` and `request`, so this file never touches a camera or microphone interface
/// an app doesn't use (Apple rejects apps that mention them without a reason).
struct AppPermission: Identifiable {
    let id: String, symbol: String, title: String, reason: String
    var isOptional = false
    /// Mac: the pane in System Settings, for example "Privacy_Microphone".
    var pane: String?
    /// Mac, for an app that can make the system forget a "no" and ask once more.
    var askAgain: (@MainActor () async -> Void)?
    let status: @MainActor () async -> AppPermissionStatus
    /// Shows the system's own question.
    let request: @MainActor () async -> Void

    static func notifications(title: String = AppScreenWords.current.notifications, reason: String, isOptional: Bool = true) -> AppPermission {
        AppPermission(id: "notifications", symbol: "bell.badge", title: title, reason: reason, isOptional: isOptional, pane: "Privacy_Notifications",
            status: {
                switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
                case .notDetermined: return .notAsked
                case .denied: return .denied
                default: return .allowed
                }
            },
            request: { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) })
    }

    #if os(macOS)
    static func accessibility(title: String = AppScreenWords.current.accessibility, reason: String, isOptional: Bool = false) -> AppPermission {
        AppPermission(id: "accessibility", symbol: "accessibility", title: title, reason: reason, isOptional: isOptional, pane: "Privacy_Accessibility",
            status: { AXIsProcessTrusted() ? .allowed : .notAsked },
            request: { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) })
    }
    #endif
}

struct AppScreensAbout {
    /// The app's name on nsbmedia.ch. Its messages are in https://nsbmedia.ch/assets/app-messages/<id>.json.
    let id: String, name: String, icon: Image, line: String
    var points: [AppScreenPoint] = []
    var permissions: [AppPermission] = []
    /// Mac: the app's own updater. iPhone and iPad: opens the App Store page.
    let update: @MainActor () -> Void
    /// False while an update or news would disturb: during a call, a recording, full screen, another sheet.
    var mayShow: @MainActor () -> Bool = { true }
    /// False if the user switched off automatic checks. Then nothing is fetched.
    var mayFetch: @MainActor () -> Bool = { true }
    /// For an app whose own colour isn't the system's.
    var tint: Color = .accentColor
    #if os(macOS)
    /// The switch "Check Automatically" of the app's own updater. The welcome asks about it, and for new users it stays off until they say yes.
    /// Nil if this build can't update itself. Not a `Binding`: while a view is being updated, that one answers with the value it had when it was made.
    var automaticUpdates: (isOn: @MainActor () -> Bool, set: @MainActor (Bool) -> Void)?
    /// `.floating` for an app whose own window can stay on top, or this one would open behind it.
    var level: NSWindow.Level = .normal
    #endif
}

// MARK: - What the server says

/// Text in several languages: {"en": "...", "de": "..."}.
struct AppMessageText: Decodable {
    let all: [String: String]
    init(from decoder: Decoder) throws { all = try decoder.singleValueContainer().decode([String: String].self) }
    var text: String { all[AppScreenWords.language] ?? all["en"] ?? all.values.first ?? "" }
}

struct AppMessages: Decodable {
    struct Update: Decodable {
        /// Older versions are told once about the new one, and once more after two weeks.
        let recommended: String?
        /// Older versions are told on every launch, without asking the server again. They can still be used.
        let required: String?
        /// The new version needs at least this system. Devices with an older one aren't asked.
        let system: String?
        let text: AppMessageText?
    }
    struct Point: Decodable { let symbol: String; let title: AppMessageText; let text: AppMessageText }
    struct Link: Decodable { let title: AppMessageText; let url: URL }
    struct News: Decodable, Identifiable {
        let id: String
        let platforms: [String]
        /// First app version that has the feature, and the days on which the news is shown.
        let since: String, from: String, until: String
        let title: AppMessageText, text: AppMessageText
        let image: String?, points: [Point]?, link: Link?
    }

    let update: [String: Update], news: [News]

    private struct Maybe<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }
    private enum Keys: CodingKey { case format, update, news }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        guard try c.decode(Int.self, forKey: .format) == 1 else { update = [:]; news = []; return }
        // A mistake in one entry must not take the others with it.
        update = ((try? c.decode([String: Maybe<Update>].self, forKey: .update)) ?? [:]).compactMapValues(\.value)
        news = ((try? c.decode([Maybe<News>].self, forKey: .news)) ?? []).compactMap(\.value)
    }

    static let folder = URL(string: "https://nsbmedia.ch/assets/app-messages/")!
    #if os(macOS)
    static let platform = "mac"
    #else
    static let platform = "ios"
    #endif

    /// Messages may only lead to the user's own pages and to the App Store.
    static func isOurs(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host()?.lowercased(), !url.path().contains("..") else { return false }
        return host == "nsbmedia.ch" || host.hasSuffix(".nsbmedia.ch") || host == "apps.apple.com"
            || host == "github.com" && url.path().hasPrefix("/the-shoemaker/")
    }
    /// 1.10 is newer than 1.9, and 2.0 is the same as 2.
    static func isOlder(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l < r }
        }
        return false
    }
}

// MARK: - Deciding what to show

@MainActor
final class AppScreens: ObservableObject {
    enum Screen: Identifiable {
        case welcome, permission(AppPermission), update(AppMessages.Update, required: Bool), news(AppMessages.News, picture: Image?)
        var id: String {
            switch self {
            case .welcome: "welcome"
            case .permission(let p): "permission " + p.id
            case .update: "update"
            case .news(let n, _): "news " + n.id
            }
        }
    }

    let about: AppScreensAbout
    let version: String
    @Published var screen: Screen? { didSet { if screen == nil, oldValue != nil { closed(); closed = {} } } }
    private let defaults: UserDefaults, source: URL
    private var closed: () -> Void = {}, isChecking = false, launchedNow = true
    #if os(macOS)
    private var window: AppScreensWindow?
    #else
    @Published fileprivate var places: [UUID] = []
    #endif

    /// `version`, `defaults` and `source` are there for tests.
    init(about: AppScreensAbout, version: String? = nil, defaults: UserDefaults = .standard, source: URL? = nil) {
        self.about = about; self.defaults = defaults
        self.version = version ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        self.source = source ?? AppMessages.folder.appending(path: about.id + ".json")
    }

    /// Once per launch. `isNewUser` must be false for people who used the app before it had these screens.
    func start(isNewUser: Bool, done: @escaping () -> Void = {}) {
        guard !defaults.bool(forKey: "screens.welcomed") else { return }
        defaults.set(true, forKey: "screens.welcomed")
        guard isNewUser else { return }
        // Everything is new to them. News starts with whatever comes after today.
        defaults.set(Self.day(Date()), forKey: "screens.newsAfter")
        defaults.set(Date(), forKey: "screens.checked")
        #if os(macOS)
        // Looking for updates starts with their yes, also in an app where it is on by default.
        about.automaticUpdates?.set(false)
        #endif
        show(.welcome, closed: done)
    }

    /// What the welcome goes through. The question about updates comes before the permissions, because macOS may restart the app for one of those.
    enum Step { case hello, updates, permissions }
    var steps: [Step] {
        var steps = [Step.hello]
        #if os(macOS)
        if about.automaticUpdates?.isOn() == false { steps.append(.updates) }
        #endif
        return steps + (about.permissions.isEmpty ? [] : [.permissions])
    }

    /// Asks for one permission at the moment it is needed, with the reason first.
    func ask(for permission: AppPermission, done: @escaping (Bool) -> Void) {
        Task {
            if await permission.status() == .allowed { done(true); return }
            show(.permission(permission)) { Task { done(await permission.status() == .allowed) } }
        }
    }

    /// Looks for a message, once a day at most, and shows it if this is a good moment.
    func check() {
        guard !isChecking, screen == nil, about.mayShow() else { return }
        let isLaunch = launchedNow
        launchedNow = false
        if let last = defaults.object(forKey: "screens.checked") as? Date, abs(last.timeIntervalSinceNow) < 20 * 3600 {
            // Asked today already. An update that is required is shown again from what was answered then.
            if isLaunch, defaults.bool(forKey: "screens.required"), let kept = defaults.data(forKey: "screens.last"),
               let messages = try? JSONDecoder().decode(AppMessages.self, from: kept), case .update(let u, true)? = choose(from: messages) { show(.update(u, required: true)) }
            return
        }
        guard about.mayFetch() else { return }
        #if os(macOS)
        // Who said no to looking for updates isn't asked about on the server either.
        guard about.automaticUpdates?.isOn() != false else { return }
        #endif
        isChecking = true
        // Counts whether or not there is an answer: once a day at most, as the privacy policy says.
        defaults.set(Date(), forKey: "screens.checked")
        Task {
            defer { isChecking = false }
            guard let messages = await fetch() else { return }
            guard let next = choose(from: messages) else { return }
            var ready = next
            if case .news(let news, _) = next, let name = news.image { ready = .news(news, picture: await picture(name)) }
            // Something else may have started while the network was slow. Then it waits for the next day.
            guard screen == nil, about.mayShow() else { return }
            remember(ready)
            show(ready)
        }
    }

    func show(_ screen: Screen, closed: @escaping () -> Void = {}) {
        self.closed = closed
        self.screen = screen
        #if os(macOS)
        window = AppScreensWindow(self, screen)
        #endif
    }

    /// The message for this version, system and day, if there is one. Never more than one.
    func choose(from messages: AppMessages, now: Date = Date(), platform: String = AppMessages.platform) -> Screen? {
        if let u = messages.update[platform], u.system.map({ !AppMessages.isOlder(Self.system, than: $0) }) ?? true {
            let required = u.required.map { AppMessages.isOlder(version, than: $0) } ?? false
            defaults.set(required, forKey: "screens.required")
            if required { return .update(u, required: true) }
            if let new = u.recommended, AppMessages.isOlder(version, than: new) {
                let shown = defaults.dictionary(forKey: "screens.updates")?[new] as? [Date] ?? []
                if shown.isEmpty || shown.count == 1 && now.timeIntervalSince(shown[0]) > 14 * 86400 { return .update(u, required: false) }
            }
        } else { defaults.set(false, forKey: "screens.required") }
        let today = Self.day(now), after = defaults.string(forKey: "screens.newsAfter") ?? "", seen = defaults.stringArray(forKey: "screens.news") ?? []
        let fitting = messages.news.filter {
            $0.platforms.contains(platform) && !AppMessages.isOlder(version, than: $0.since) && $0.from <= today && today <= $0.until
                && $0.from > after && !seen.contains($0.id)
        }
        return fitting.max { $0.from < $1.from }.map { .news($0, picture: nil) }
    }

    private func remember(_ screen: Screen) {
        switch screen {
        case .update(let u, false):
            guard let new = u.recommended else { return }
            let shown = defaults.dictionary(forKey: "screens.updates")?[new] as? [Date] ?? []
            defaults.set([new: shown + [Date()]], forKey: "screens.updates")
        case .news(let n, _):
            defaults.set((defaults.stringArray(forKey: "screens.news") ?? []) + [n.id], forKey: "screens.news")
            // Older news that was missed isn't made up for.
            defaults.set(n.from, forKey: "screens.newsAfter")
        default: break
        }
    }

    // MARK: Network: two plain files, no cookies, nothing about the user or the device

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 10; c.timeoutIntervalForResource = 20
        c.httpShouldSetCookies = false; c.httpAdditionalHeaders = ["User-Agent": "AppMessages/1", "Accept-Language": "*"]
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    private func load(_ url: URL, limit: Int) async -> Data? {
        if url.isFileURL { return try? Data(contentsOf: url) } // only from `source` in tests
        guard let (data, answer) = try? await Self.session.data(from: url), let http = answer as? HTTPURLResponse,
              http.statusCode == 200, http.url.map(AppMessages.isOurs) == true, data.count <= limit else { return nil }
        return data
    }
    private func fetch() async -> AppMessages? {
        guard let data = await load(source, limit: 100_000) else { return nil }
        guard let messages = try? JSONDecoder().decode(AppMessages.self, from: data) else { return nil }
        defaults.set(data, forKey: "screens.last")
        return messages
    }
    func picture(_ name: String) async -> Image? {
        guard !name.contains(".."), !name.contains(":"), !name.hasPrefix("/"),
              let data = await load(source.deletingLastPathComponent().appending(path: name), limit: 3_000_000) else { return nil }
        #if os(macOS)
        return NSImage(data: data).map(Image.init(nsImage:))
        #else
        return UIImage(data: data).map(Image.init(uiImage:))
        #endif
    }

    private static var system: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }
    static func day(_ date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
}

// MARK: - Words

/// English and German. An app with more languages sets `current` to its own words before it shows anything.
struct AppScreenWords {
    var welcome = "Welcome to %@", next = "Continue", start = "Get Started", done = "Done", later = "Not Now", close = "Close"
    var setup = "Set up %@", setupLine = "You can change all of this later in the settings."
    var allow = "Allow…", settings = "Open Settings", allowed = "Allowed", optional = "Optional", restart = "Restart App", again = "Ask Again", turnOn = "Turn On…", settingsShort = "Settings"
    var denied = "This is switched off. You can turn it on in the system settings."
    var notifications = "Notifications", accessibility = "Accessibility"
    var update = "Update", updateTitle = "A new version is here", updateText = "Version %@ of %@ is ready."
    var requiredTitle = "Please update %@", requiredText = "This version is out of date and may not work properly any more."
    var keepTitle = "Keep %@ up to date?", keepText = "%@ can look for a new version and important notices once a day. You can change this later in the settings.", keep = "Check Automatically"

    static let german = AppScreenWords(
        welcome: "Willkommen bei %@", next: "Weiter", start: "Los geht’s", done: "Fertig", later: "Nicht jetzt", close: "Schliessen",
        setup: "%@ einrichten", setupLine: "Das alles kannst du später in den Einstellungen ändern.",
        allow: "Erlauben …", settings: "Einstellungen öffnen", allowed: "Erlaubt", optional: "Freiwillig", restart: "App neu starten", again: "Nochmals fragen", turnOn: "Einschalten …", settingsShort: "Einstellungen",
        denied: "Das ist ausgeschaltet. Du kannst es in den Systemeinstellungen einschalten.",
        notifications: "Mitteilungen", accessibility: "Bedienungshilfen",
        update: "Aktualisieren", updateTitle: "Es gibt eine neue Version", updateText: "Version %@ von %@ ist da.",
        requiredTitle: "Bitte aktualisiere %@", requiredText: "Diese Version ist veraltet und funktioniert vielleicht nicht mehr richtig.",
        keepTitle: "%@ aktuell halten?", keepText: "%@ kann einmal am Tag nach einer neuen Version und wichtigen Hinweisen suchen. Du kannst das später in den Einstellungen ändern.", keep: "Automatisch suchen")
    /// The language the app itself runs in, so an English app never shows a German screen.
    static let language = String((Bundle.main.preferredLocalizations.first ?? "en").prefix(2))
    nonisolated(unsafe) static var current = language == "de" ? german : AppScreenWords()
}

// MARK: - The screens

/// Follows the permissions while they are on screen, also after a visit to the system settings.
@MainActor
final class AppPermissionList: ObservableObject {
    let all: [AppPermission]
    @Published var status: [String: AppPermissionStatus] = [:]
    @Published private var asked: Set<String> = []
    @Published var step = 0
    /// Mac: the pages of the welcome. Kept from its start, so that an answer doesn't change the way.
    var steps: [AppScreens.Step] = [.hello]
    /// What the app is started with when it restarts from here, so that it comes back to where it was.
    let arguments: [String]
    init(_ all: [AppPermission], arguments: [String] = []) { self.all = all; self.arguments = arguments }

    func refresh() async { for p in all { let s = await p.status(); if status[p.id] != s { status[p.id] = s } } }
    func follow() async { while !Task.isCancelled { await refresh(); try? await Task.sleep(for: .seconds(1)) } }
    func ask(_ p: AppPermission) async { visits += 1; await p.request(); asked.insert(p.id); await refresh() }
    func askAgain(_ p: AppPermission) async { visits += 1; await p.askAgain?(); await refresh() }
    func openSettings(_ p: AppPermission) { visits += 1; Self.openSettings(p) }
    /// Goes up whenever a button leads to the system, where something may change soon.
    @Published private(set) var visits = 0
    /// For a settings page, which can stay open all day: asks once, and every second only for the three minutes after a button was pressed.
    func followForAWhile() async {
        await refresh()
        guard visits > 0 else { return }
        for _ in 0..<180 { try? await Task.sleep(for: .seconds(1)); if Task.isCancelled { return }; await refresh() }
    }
    /// The system asks only once. After that, only its settings help.
    func needsSettings(_ p: AppPermission) -> Bool { status[p.id] == .denied || status[p.id] == .notAsked && asked.contains(p.id) }

    private static func openSettings(_ p: AppPermission) {
        #if os(macOS)
        let pane = p.id == "notifications" ? "com.apple.Notifications-Settings.extension" : "com.apple.preference.security?" + (p.pane ?? "")
        if let url = URL(string: "x-apple.systempreferences:" + pane) { NSWorkspace.shared.open(url) }
        #else
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        #endif
    }
    #if os(macOS)
    func restart() {
        let c = NSWorkspace.OpenConfiguration(); c.createsNewApplicationInstance = true; c.arguments = arguments
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: c) { _, error in
            if error == nil { DispatchQueue.main.async { NSApp.terminate(nil) } }
        }
    }
    #endif
}

/// The name of a permission, and that it's optional if it is.
struct AppPermissionName: View {
    let permission: AppPermission
    var body: some View {
        if permission.isOptional {
            // Where both don't fit in one line, "Optional" goes below the name. Side by side, both would break inside their words.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 6) { name; optional }
                VStack(alignment: .leading, spacing: 0) { name; optional }
            }
        } else { name }
    }
    private var name: some View { Text(permission.title) }
    private var optional: some View { Text(AppScreenWords.current.optional).font(.caption).fontWeight(.regular).foregroundStyle(.secondary) }
}

/// How a permission stands: the green checkmark, or the one button that helps. The same in the welcome screen and in the settings.
struct AppPermissionEnd: View {
    @ObservedObject var list: AppPermissionList
    let permission: AppPermission
    /// iPhone: a shorter word on the button, so that the name keeps its room.
    var isShort = false
    private var words: AppScreenWords { .current }
    var body: some View {
        switch list.status[permission.id] {
        case nil: Color.clear.frame(width: 1, height: 1)
        case .allowed: PartStatus(words.allowed, .good).fixedSize()
        #if os(macOS)
        case .needsRestart: Button(words.restart) { list.restart() }
        #endif
        default:
            if list.needsSettings(permission) {
                #if os(macOS)
                if permission.askAgain != nil {
                    ViewThatFits(in: .horizontal) { HStack(spacing: 8) { again; settings }; VStack(alignment: .trailing, spacing: 6) { again; settings } }
                } else { settings }
                #else
                settings
                #endif
            } else { Button(ask) { Task { await list.ask(permission) } } }
        }
    }
    /// Apple doesn't want an "Allow" of our own before the system's on an iPhone.
    private var ask: String {
        #if os(macOS)
        words.allow
        #else
        words.turnOn
        #endif
    }
    private var again: some View { Button(words.again) { Task { await list.askAgain(permission) } } }
    private var opens: String {
        #if os(macOS)
        words.settings
        #else
        isShort ? words.settingsShort : words.settings
        #endif
    }
    private var settings: some View { Button(opens) { list.openSettings(permission) } }
}

struct AppScreenView: View {
    @ObservedObject var screens: AppScreens
    let screen: AppScreens.Screen
    @StateObject private var list: AppPermissionList
    @Environment(\.openURL) private var openURL
    @Environment(\.self) private var environment
    #if os(macOS)
    @Environment(\.controlActiveState) private var windowState
    #endif
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var about: AppScreensAbout { screens.about }
    private var words: AppScreenWords { .current }

    init(screens: AppScreens, screen: AppScreens.Screen) {
        self.screens = screens; self.screen = screen
        if case .permission(let p) = screen { _list = StateObject(wrappedValue: AppPermissionList([p])) }
        else {
            _list = StateObject(wrappedValue: {
                let list = AppPermissionList(screens.about.permissions)
                if case .welcome = screen { list.steps = screens.steps }
                return list
            }())
        }
    }

    var body: some View {
        content.tint(about.tint)
            .task { if !list.all.isEmpty { await list.follow() } }
    }
    private func close() { screens.screen = nil }
    private func go(to step: Int) { withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { list.step = step } }

    @ViewBuilder private var content: some View {
        switch screen {
        case .welcome:
            if list.step == 0 {
                AppScreenPage(title: String(format: words.welcome, about.name), text: about.line, points: about.points) { AppScreenIcon(icon: about.icon) }
                    buttons: { main(list.steps.count == 1 ? words.start : words.next) { next(after: 0) } }
            } else {
                #if os(macOS)
                switch list.steps[list.step] {
                case .updates: keepUpToDate
                default: setup
                }
                #else
                setup
                #endif
            }
        case .permission(let p): onePermission(p, last: true) { close() }
        case .update(let update, let required):
            AppScreenPage(title: required ? String(format: words.requiredTitle, about.name) : words.updateTitle,
                          text: update.text?.text ?? (required ? words.requiredText : String(format: words.updateText, update.recommended ?? "", about.name)), points: []) {
                AppScreenIcon(icon: about.icon)
            } buttons: {
                main(words.update) { close(); about.update() }
                second(words.later)
            }
        case .news(let news, let picture):
            let link = news.link.flatMap { AppMessages.isOurs($0.url) ? $0 : nil }
            AppScreenPage(title: news.title.text, text: news.text.text,
                          points: (news.points ?? []).map { AppScreenPoint($0.symbol, $0.title.text, $0.text.text) }) {
                if let picture {
                    picture.resizable().scaledToFit().frame(maxHeight: 260).clipShape(.rect(cornerRadius: 16)).accessibilityHidden(true)
                } else { AppScreenIcon(icon: about.icon) }
            } buttons: {
                if let link {
                    main(link.title.text) { close(); openURL(link.url) }
                    second(words.close)
                } else { main(words.next) { close() } }
            }
        }
    }

    // MARK: Permissions

    #if os(macOS)
    private func next(after step: Int) { if step + 1 < list.steps.count { go(to: step + 1) } else { close() } }

    /// A real question with two answers. Closing the window means no, as everywhere.
    private var keepUpToDate: some View {
        AppScreenPage(title: String(format: words.keepTitle, about.name), text: String(format: words.keepText, about.name), points: []) {
            Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 64, weight: .medium)).foregroundStyle(.tint).frame(height: 110).accessibilityHidden(true)
        } buttons: {
            main(words.keep) { about.automaticUpdates?.set(true); next(after: list.step) }
            second(words.later) { next(after: list.step) }
        }
    }

    /// Mac: all of them on one page, because each one leads to the system settings and back.
    private var setup: some View {
        AppScreenPage(title: String(format: words.setup, about.name), text: words.setupLine, points: []) { EmptyView() } middle: {
            VStack(spacing: 0) {
                ForEach(list.all) { p in
                    if p.id != list.all.first?.id { Divider().padding(.leading, 44) }
                    row(p)
                }
            }
            .partCard()
        } buttons: {
            // Nobody gets stuck here: what's missing is asked for again where it is needed.
            main(list.all.allSatisfy { list.status[$0.id] == .allowed } ? words.done : words.next) { close() }
        }
    }

    private func row(_ p: AppPermission) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: p.symbol).font(.system(size: 17)).foregroundStyle(.tint).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                AppPermissionName(permission: p).fontWeight(.medium)
                Text(p.reason).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            AppPermissionEnd(list: list, permission: p)
        }
        .padding(12)
    }
    #else
    /// iPhone and iPad: one page per permission, and its only button leads to the system's question. Apple asks for this:
    /// no "Allow" on our own page and no way around the question, where people can say no.
    private func next(after step: Int) {
        Task {
            await list.refresh()
            let open = list.all.indices.first { $0 >= step && list.status[list.all[$0].id] == .notAsked }
            if let open { go(to: open + 1) } else { close() }
        }
    }
    @ViewBuilder private var setup: some View {
        let p = list.all[min(list.step, list.all.count) - 1]
        onePermission(p, last: false) { next(after: list.step) }.id(p.id).transition(.opacity)
    }
    #endif

    @ViewBuilder private func onePermission(_ p: AppPermission, last: Bool, then: @escaping () -> Void) -> some View {
        let off = list.needsSettings(p)
        AppScreenPage(title: p.title, text: last && off ? p.reason + "\n\n" + words.denied : p.reason, points: []) {
            Image(systemName: p.symbol).font(.system(size: 64, weight: .medium)).foregroundStyle(.tint).frame(height: 110).accessibilityHidden(true)
        } buttons: {
            if last && list.status[p.id] == .allowed { main(words.done, action: then) }
            else if last && off { main(words.settings) { list.openSettings(p) }; second(words.close) }
            else { main(words.next) { Task { await list.ask(p); if !last || list.status[p.id] == .allowed { then() } } } }
        }
    }

    // MARK: Buttons

    /// Behind another window, such as the system settings while something is allowed there, macOS draws the button grey.
    private var titleColour: Color {
        #if os(macOS)
        if windowState == .inactive { return .primary }
        #endif
        return isBright ? .black : .white
    }
    /// White can't be read on a bright colour such as orange or yellow.
    private var isBright: Bool {
        let c = about.tint.resolve(in: environment)
        return 0.2126 * c.linearRed + 0.7152 * c.linearGreen + 0.0722 * c.linearBlue > 0.36
    }

    private func main(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).fontWeight(.semibold).foregroundStyle(titleColour).frame(maxWidth: .infinity).padding(.vertical, 4) }
            .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
    }
    private func second(_ title: String, action: (() -> Void)? = nil) -> some View {
        Button(action: action ?? close) { Text(title).frame(maxWidth: .infinity).padding(.vertical, 4).contentShape(.rect) }
            .buttonStyle(.plain).foregroundStyle(.secondary).keyboardShortcut(.cancelAction)
    }
}

/// How high text and buttons are together, so the Mac window can be high enough for long texts in any language.
private struct AppScreenHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value += nextValue() }
}
private struct AppScreenMeasure: ViewModifier {
    func body(content: Content) -> some View { content.background { GeometryReader { Color.clear.preference(key: AppScreenHeight.self, value: $0.size.height) } } }
}

/// The app's icon with a soft light in its own colours behind it, as at the top of About.
private struct AppScreenIcon: View {
    let icon: Image
    var body: some View {
        icon.resizable().scaledToFit().frame(width: 104, height: 104)
            .background { icon.resizable().scaledToFit().frame(width: 190, height: 190).blur(radius: 50).opacity(0.45) }
            .accessibilityHidden(true)
    }
}

/// Every screen has this shape: picture, title, text, points, and the buttons at the bottom. Long text scrolls behind them.
private struct AppScreenPage<Top: View, Middle: View, Buttons: View>: View {
    let title: String, text: String, points: [AppScreenPoint]
    @ViewBuilder var top: Top
    @ViewBuilder var middle: Middle
    @ViewBuilder var buttons: Buttons

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                top
                VStack(spacing: 8) {
                    Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                    if !text.isEmpty { Text(text).font(.body).foregroundStyle(.secondary) }
                }
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                if !points.isEmpty {
                    VStack(alignment: .leading, spacing: 18) { ForEach(points) { point($0) } }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                middle
            }
            .frame(maxWidth: 440).padding(.horizontal, 28).padding(.top, 52).padding(.bottom, 24)
            .modifier(AppScreenMeasure())
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) { buttons }.frame(maxWidth: 360).padding(.horizontal, 28).padding(.top, 12).padding(.bottom, 20)
                .modifier(AppScreenMeasure())
                .frame(maxWidth: .infinity)
                // Long text runs out softly on its way behind the buttons. With nothing underneath, it can't be seen.
                .background {
                    Rectangle().fill(.background)
                        .mask { VStack(spacing: 0) { PartFade.edge(.top).frame(height: 76); Color.black } }
                        .padding(.top, -48).ignoresSafeArea(edges: .bottom).allowsHitTesting(false).accessibilityHidden(true)
                }
        }
        #if os(iOS)
        // An iPad's sheet is see-through. Without a ground of its own, the page would have another colour than the part around the buttons.
        .background(Color(uiColor: .systemBackground), ignoresSafeAreaEdges: .all)
        #endif
    }

    private func point(_ p: AppScreenPoint) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: p.symbol).font(.title2).foregroundStyle(.tint).frame(width: 34).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.title).font(.headline)
                Text(p.text).font(.subheadline).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
extension AppScreenPage where Middle == EmptyView {
    init(title: String, text: String, points: [AppScreenPoint], @ViewBuilder top: () -> Top, @ViewBuilder buttons: () -> Buttons) {
        self.init(title: title, text: text, points: points, top: top, middle: { EmptyView() }, buttons: buttons)
    }
}

// MARK: - Showing them

#if os(macOS)
/// One small window for all of them. Closing it with the red button is the same as "Not Now".
@MainActor
private final class AppScreensWindow: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private weak var screens: AppScreens?
    private var watch: Any?

    init(_ screens: AppScreens, _ screen: AppScreens.Screen) {
        self.screens = screens
        let height: CGFloat = switch screen {
        case .welcome: 600
        case .news(let n, let picture): (picture == nil ? 420 : 560) + CGFloat(min(n.points?.count ?? 0, 3)) * 60
        case .update, .permission: 420
        }
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: height), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        window.title = screens.about.name
        window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true
        for button in [NSWindow.ButtonType.miniaturizeButton, .zoomButton] { window.standardWindowButton(button)?.isHidden = true }
        window.isMovableByWindowBackground = true; window.isReleasedWhenClosed = false
        let own = window
        let host = NSHostingView(rootView: AppScreenView(screens: screens, screen: screen).onPreferenceChange(AppScreenHeight.self) { needed in
            // Grows for long texts, never shrinks while it is open. The top edge stays where it is.
            Task { @MainActor in
                let titleBar = own.frame.height - own.contentLayoutRect.height, most = (own.screen ?? NSScreen.main)?.visibleFrame.height ?? 900
                let height = min(needed + titleBar, most)
                guard needed > 0, height > own.frame.height + 1 else { return }
                own.setFrame(NSRect(x: own.frame.minX, y: own.frame.maxY - height, width: own.frame.width, height: height), display: true)
            }
        })
        host.sizingOptions = []
        window.contentView = host
        window.delegate = self
        window.level = screens.about.level
        window.center()
        watch = screens.$screen.dropFirst().sink { [weak self] new in if new == nil { self?.window.close() } }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ notification: Notification) {
        watch = nil
        if screens?.screen != nil { screens?.screen = nil }
    }
}
#else
extension View {
    /// Once, on the root view.
    func appScreens(_ screens: AppScreens) -> some View { modifier(AppScreensSheet(screens: screens)) }
}
private struct AppScreensSheet: ViewModifier {
    @ObservedObject var screens: AppScreens
    @StateObject private var me = Me()
    private final class Me: ObservableObject { let id = UUID() }
    /// Only the topmost place shows it: a sheet can't open behind another one.
    private var mine: Binding<AppScreens.Screen?> { Binding(get: { screens.places.last == me.id ? screens.screen : nil }, set: { if $0 == nil { screens.screen = nil } }) }
    func body(content: Content) -> some View {
        content.onAppear { if !screens.places.contains(me.id) { screens.places.append(me.id) } }
            .onDisappear { screens.places.removeAll { $0 == me.id } }
        .sheet(item: mine) { screen in
            AppScreenView(screens: screens, screen: screen)
                .interactiveDismissDisabled({ if case .welcome = screen { true } else { false } }())
        }
    }
}
#endif
