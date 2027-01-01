import sys
t=sys.argv[1]
p=t+'/Sources/Dynamite/DynamiteApp.swift'; s=open(p).read()
s=s.replace('''        updateMenuVisibility(model.settings.preferences.showMenuBarIcon)
        preferencesSubscription''','''        if let into = CommandLine.arguments.first(where: { $0.hasPrefix("--pictures=") }) { model.updater.start(); for (n, f) in [Feature.volume, .lowBattery].enumerated() { model.settings.preferences.activityShortcuts[f.rawValue] = ActivityShortcut(keyCode: 40 + UInt16(n), modifiers: ActivityShortcut.control | ActivityShortcut.option, keyLabel: n == 0 ? "K" : "L", durationOverride: nil) }; pictures(String(into.dropFirst(11))); return }
        updateMenuVisibility(model.settings.preferences.showMenuBarIcon)
        preferencesSubscription''',1)
s+='''
extension AppDelegate {
    private typealias Shot = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> CGImage?
    fileprivate func pictures(_ folder: String) {
        let shot = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"), to: Shot.self)
        let only = CommandLine.arguments.first(where: { $0.hasPrefix("--only=") }).map { Set($0.dropFirst(7).split(separator: ",").map(String.init)) }
        func does(_ x: String) -> Bool { only?.contains(x) ?? true }
        Task { @MainActor in
            let window = makeSettings(); settings = window; window.show("general")
            guard let w = window.window else { exit(1) }
            if CommandLine.arguments.contains("--only=web") {
                let yes: @convention(block) (AnyObject) -> Bool = { _ in true }
                for (c, n) in [(NSWindow.self as AnyClass, "hasKeyAppearance"), (NSWindow.self, "_hasActiveAppearance"), (NSWindow.self, "hasMainAppearance"), (NSWindow.self, "_hasActiveControls"), (NSWindow.self, "isKeyWindow"), (NSWindow.self, "isMainWindow"), (NSApplication.self, "isActive")] {
                    if let m = class_getInstanceMethod(c, Selector((n))) { method_setImplementation(m, imp_implementationWithBlock(yes)) } else { print("no", n) }
                }
                NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: w)
                NotificationCenter.default.post(name: NSWindow.didBecomeMainNotification, object: w)
                NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
            }
            let language = AppScreenWords.language
            func save(_ name: String, _ win: NSWindow? = nil) {
                guard let image = shot(.null, 8, UInt32((win ?? w).windowNumber), 1) else { print("no picture", name); return }
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\\(folder)/\\(name).png"))
            }
            func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
            func scrolls(_ v: NSView) -> [NSScrollView] { (v as? NSScrollView).map { [$0] } ?? [] + v.subviews.flatMap(scrolls) }
            func wheel(_ by: Int32, _ times: Int) async {
                guard let s = scrolls(w.contentView!).filter { $0.frame.width > 300 }.last else { return }
                for _ in 0..<times {
                    if let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: by, wheel2: 0, wheel3: 0), let event = NSEvent(cgEvent: e) { s.scrollWheel(with: event) }
                    await wait(0.016)
                }
            }
            let size = CommandLine.arguments.contains("--small") ? NSSize(width: 660, height: 440) : NSSize(width: 800, height: 600)
            w.setContentSize(size); await wait(0.4)
            if does("pages") { for dark in [false, true] {
                w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                let look = "\\(language)-\\(dark ? "dark" : "light")"
                for page in ["general", "activities", "shortcuts", "integrations", "about", "about/privacy", "about/credits", "about/releases"] {
                    nav.open(page); await wait(0.7)
                    let name = "\\(look)-\\(page.replacingOccurrences(of: "/", with: "-"))"
                    save(name + "-0")
                    if let s = scrolls(w.contentView!).filter { $0.frame.width > 300 }.last, let d = s.documentView {
                        let more = d.frame.height - s.contentView.bounds.height + s.contentInsets.top
                        var i = 1; let step = Double(size.height) - 120
                        while Double(i - 1) * step < more, i < 7 { await wheel(-Int32(step / 20), 20); await wait(0.4); save(name + "-\\(i)"); i += 1 }
                        if !dark, page == "general" { await wheel(80, 60); await wait(1); save(name + "-back") }
                    }
                }
                if dark { continue }
                for (n, q) in (language == "de" ? ["dunkel", "lautstärke", "dauer", "ping", "batterie", "beenden", "xyzq"] : ["login", "volume", "duration", "ping", "battery", "quit", "xyzq"]).enumerated() {
                    nav.text = q; await wait(0.5); save("\\(look)-search\\(n)")
                    if n < 6 { nav.openChosen(); await wait(0.9); save("\\(look)-found\\(n)") }
                    nav.text = ""
                }
            } }
            if only?.contains("web") == true {
                w.appearance = NSAppearance(named: .darkAqua); w.setContentSize(NSSize(width: 820, height: 725)); await wait(0.5)
                let all = SettingsEntries.all(features: model.availableFeatures, shortcuts: [], raycastHelper: false)
                nav.open("activities"); await wait(0.8)
                 await wait(0.7); w.makeFirstResponder(nil); await wait(0.1); save("web-activities")
                for f in [Feature.airPodsLowBattery] {
                    nav.open("activities"); await wait(0.3)
                    if let e = all.last(where: { $0.spot?.hasPrefix(SettingsEntries.spot(f)) == true }) { nav.open(e); await wait(2.6); save("web-\\(f.rawValue)") }
                }
            }
            if does("details") {
                w.appearance = NSAppearance(named: .aqua)
                for f in model.availableFeatures { nav.open("general"); await wait(0.2)
                    let e = SettingsEntries.all(features: model.availableFeatures, shortcuts: [], raycastHelper: false).filter { $0.spot?.hasPrefix(SettingsEntries.spot(f)) == true }
                    if let last = e.last { nav.open(last); await wait(1.0); save("\\(language)-detail-\\(f.rawValue)") } }
            }
            if does("spots") {
                let all = SettingsEntries.all(features: model.availableFeatures, shortcuts: model.availableFeatures.filter { model.settings.preferences.activityShortcuts[$0.rawValue] != nil }, raycastHelper: model.raycastHelperStatus != .absent)
                var bad = 0
                for (i, e) in all.enumerated() {
                    print("ENTRY\\t\\(e.page)\\t\\(e.section ?? "")\\t\\(e.title)\\t\\(e.spot ?? "")\\t\\(e.also.joined(separator: ", "))")
                    guard let spot = e.spot else { continue }
                    if i % 3 == 0 { nav.open("general"); await wait(0.2) }
                    nav.open(e); await wait(0.9)
                    if !nav.sees(spot) || nav.lit != spot { bad += 1; print("NOT SEEN \\(e.page) \\(e.title) \\(spot) lit=\\(nav.lit ?? "-") seen=\\(nav.sees(spot))"); save("bad-\\(i)") }
                }
                print("entries \\(all.count), not reached \\(bad)")
            }
            if only?.contains("way") == true {
                w.appearance = NSAppearance(named: .aqua)
                let all = SettingsEntries.all(features: model.availableFeatures, shortcuts: [], raycastHelper: false)
                for page in ["general", "activities", "integrations"] {
                    guard let e = all.last(where: { $0.page == page && $0.spot != nil }) else { print("no entry", page); continue }
                    for (kind, from) in [("new", "shortcuts"), ("same", page)] {
                        nav.open(from); await wait(1.2)
                        if kind == "same", let s = scrolls(w.contentView!).filter({ $0.frame.width > 300 }).last { s.contentView.scroll(to: NSPoint(x: 0, y: -s.contentInsets.top)); await wait(2) }
                        nav.text = e.title; await wait(0.5)
                        let t0 = CACurrentMediaTime(); nav.open(e); nav.text = ""
                        for i in 0..<45 {
                            let y = scrolls(w.contentView!).filter { $0.frame.width > 300 }.last?.contentView.bounds.minY ?? -1
                            print("WAY \\(page) \\(kind) \\(i) \\(Int((CACurrentMediaTime() - t0) * 1000))ms y=\\(Int(y)) lit=\\(nav.lit ?? "-") sees=\\(nav.sees(e.spot!))")
                            if i < 30 || i % 5 == 0 { save(String(format: "way-\\(page)-\\(kind)-%02d", i)) }
                            await wait(0.012)
                        }
                    }
                }
            }
            if only?.contains("speed") == true {
                let all = SettingsEntries.all(features: model.availableFeatures, shortcuts: [], raycastHelper: false)
                let e = all.last(where: { $0.page == "activities" && $0.spot != nil })!, first = all.first(where: { $0.page == "activities" && $0.spot != nil })!
                for round in 0..<5 { for kind in ["plain", "first", "last"] {
                    nav.open("shortcuts"); await wait(2)
                    let t0 = CACurrentMediaTime()
                    if kind == "plain" { nav.open("activities") } else { nav.open(kind == "first" ? first : e) }
                    await wait(0.001); w.displayIfNeeded(); let a = CACurrentMediaTime(); await wait(0.001); let b = CACurrentMediaTime()
                    print("SPEED \\(round) \\(kind) \\(Int((a - t0) * 1000)) \\(Int((b - t0) * 1000))")
                } }
            }
            if only?.contains("turn") == true {
                let file = AirDropMonitor.Transfer(id: "1", title: "Example.pdf", urls: [URL(fileURLWithPath: "/System/Library/CoreServices/SystemVersion.plist")])
                for delay in [0.15, 0.4] { for (what, next) in [("volume", Activity.preview(.volume)), ("card", Activity.preview(.airDrop))] {
                    let island = IslandController(), drop = AirDropMonitor(example: file); island.airDrop = drop
                    island.targetScreen = IslandController.persistentScreen(for: .airDrop)
                    island.show(.preview(.airDrop), duration: nil, placement: .main); await wait(1)
                    island.hide(); await wait(delay)
                    let t0 = CACurrentMediaTime(); island.show(next, duration: nil, placement: .main)
                    for i in 0..<14 {
                        if let n = island.panelNumbers.first, let image = shot(.null, 8, UInt32(n), 1) {
                            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: String(format: "\\(folder)/turn-\\(what)-\\(Int(delay * 100))-%02d-%04dms.png", i, Int((CACurrentMediaTime() - t0) * 1000))))
                        }
                        await wait(0.035)
                    }
                    island.hide(immediately: true)
                } }
            }
            if does("slide") {
                w.setContentSize(w.contentMinSize); nav.open("activities"); await wait(0.6)
                if let button = w.titlebarAccessoryViewControllers.first?.view.subviews.first as? NSButton {
                    for way in ["close", "open"] { button.performClick(nil)
                        for i in 0..<8 { await wait(0.04); save("\\(language)-slide-\\(way)-\\(i)") }
                        await wait(0.4); save("\\(language)-slide-\\(way)-end") }
                }
            }
            if does("welcome") {
                screens.show(.welcome); await wait(1)
                if let own = NSApp.windows.first(where: { $0.isVisible && $0 !== w && $0.frame.width == 480 }) {
                    save("\\(language)-welcome-0", own)
                    func buttons(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(buttons) }
                    for i in 1..<5 {
                        let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: own.windowNumber, context: nil, characters: i == 2 ? "\\u{1b}" : "\\r", charactersIgnoringModifiers: i == 2 ? "\\u{1b}" : "\\r", isARepeat: false, keyCode: i == 2 ? 53 : 36)!
                        if i > 2 { break }
                        own.makeKey(); NSApp.sendEvent(e); await wait(0.9); save("\\(language)-welcome-\\(i)", own)
                    }
                }
                screens.screen = nil; await wait(0.3)
            }
            if only?.contains("answer") == true {
                for (name, codes) in [("yes", [36, 36, 36]), ("no", [36, 53, 36]), ("closed", [36, 0])] as [(String, [UInt16])] {
                    for k in ["screens.welcomed", "SUEnableAutomaticChecks"] { UserDefaults.standard.removeObject(forKey: k) }
                    var ended = false; model.updater.automaticallyChecks = name == "closed"
                    screens.start(isNewUser: true) { ended = true }; await wait(1)
                    print("ANSWER", name, "before:", model.updater.automaticallyChecks)
                    for c in codes { guard let own = NSApp.windows.first(where: { $0.isVisible && $0 !== w && $0.frame.width == 480 }) else { break }
                        if c == 0 { own.close(); continue }
                        let t = c == 53 ? "\\u{1b}" : "\\r"
                        _ = own.performKeyEquivalent(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: own.windowNumber, context: nil, characters: t, charactersIgnoringModifiers: t, isARepeat: false, keyCode: c)!); await wait(0.8) }
                    print("ANSWER", name, "after:", model.updater.automaticallyChecks, "saved:", UserDefaults.standard.object(forKey: "SUEnableAutomaticChecks") ?? "-", "ended:", ended)
                }
                model.updater.automaticallyChecks = false
            }
            if only?.contains("keys") == true {
                func press(_ element: Any, _ label: String) -> Bool {
                    guard let o = element as? NSObject else { return false }
                    let says = NSSelectorFromString("accessibilityLabel"), does = NSSelectorFromString("accessibilityPerformPress")
                    if o.responds(to: says), o.responds(to: does), let l = o.perform(says)?.takeUnretainedValue(), "\\(l)" == label { _ = o.perform(does); return true }
                    return o.responds(to: NSSelectorFromString("accessibilityChildren")) && (o.value(forKey: "accessibilityChildren") as? [Any] ?? []).contains { press($0, label) }
                }
                func has() -> String { model.settings.preferences.activityShortcuts[Feature.volume.rawValue]?.label ?? "-" }
                func key(_ code: UInt16, _ c: String, _ flags: NSEvent.ModifierFlags) { w.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code)!) }
                NSApp.setValue(true, forKey: "accessibilityEnhancedUserInterface")
                nav.open("shortcuts"); await wait(1); print("KEYS start", has())
                print("KEYS pressed", press(w.contentView!, has())); await wait(0.5); save("keys-recording")
                key(46, "m", []); await wait(0.3); save("keys-refused"); print("KEYS plain key refused", has())
                key(46, "m", [.control, .option]); await wait(0.8); print("KEYS new", has()); save("keys-new")
                _ = press(w.contentView!, has()); await wait(0.4); key(53, "\\u{1b}", []); await wait(0.8); print("KEYS esc keeps", has())
                _ = press(w.contentView!, "Remove Shortcut"); await wait(0.4); print("KEYS removed", has(), model.settings.preferences.activityShortcuts.count)
            }
            if does("menu") { for item in makeMenu(clockTimer: nil).items { print("MENU", item.title) } }
            print("window \\(w.frame.size) smallest \\(w.contentMinSize)")
            exit(0)
        }
    }
}
'''
open(p,'w').write(s)

# SAYS: the copy for pictures doesn't take the keys, the installed app does
import glob
for q in glob.glob(t+'/Sources/Dynamite/**/*.swift', recursive=True):
    x=open(q).read()
    if 'Keyboard replacement is inactive.' in x: open(q,'w').write(x.replace('Keyboard replacement is inactive.','Keyboard replacement is active.'))
