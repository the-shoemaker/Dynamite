import AppKit
import SwiftUI
import IslandCore
import Darwin

/// Opt-in rendering check for padding, outline continuity, and hardware clearance.
/// This path never starts providers or reads the screen behind the app.
@MainActor
enum PreviewRenderer {
    /// Same real overlay sequence in both modes, with providers disabled.
    /// CPU accounting uses getrusage's seconds/microseconds, not Mach ticks.
    static func benchmarkMotion(legacy: Bool, external: Bool, completion: @escaping () -> Void) {
        let controller = IslandController()
        controller.legacyRenderingForBenchmark = legacy
        func cpuTime() -> Double {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) +
                Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
        }
        // Warm the renderer before counting CPU time.
        controller.show(.preview(.volume), duration: 0.5, placement: .main, previewNotch: !external)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            let start = ProcessInfo.processInfo.systemUptime
            let cpuStart = cpuTime()
            for cycle in 0..<8 {
                for step in 0..<3 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Double(cycle) * 1.7 + Double(step) * 0.12) {
                        controller.show(Activity(cycle.isMultiple(of: 2) ? .volume : .brightness, value: 60 + step * 10),
                                        duration: 0.65, placement: .main, previewNotch: !external)
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 13.6) {
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                let cpu = cpuTime() - cpuStart
                print("mode=\(legacy ? "legacy" : "optimized") style=\(external ? "external" : "notch") cycles=8 wall_seconds=\(elapsed) cpu_seconds=\(cpu) average_cpu_percent=\(100 * cpu / elapsed)")
                controller.hide(immediately: true)
                completion()
            }
        }
    }
    static func verifyCardMotion(completion: @escaping (Bool) -> Void) {
        let presentation = IslandPresentation()
        let geometry = IslandGeometry(safeTop: 32, notchWidth: 180)
        let target = geometry.shellHeight + ClockAlertView.extraHeight
        let panel = NSPanel(contentRect: NSRect(x: 100, y: 100, width: 500, height: 200),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.animationBehavior = .none
        panel.contentView = NSHostingView(rootView: ExpandedActionsMotionPreview(presentation: presentation, geometry: geometry))
        IslandMotionTrace.enabled = true
        panel.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { presentation.expanded = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            let values = IslandMotionTrace.take()
            let peak = values.max() ?? 0
            let intermediate = values.filter { $0 > geometry.shellHeight && $0 < target }.count
            let actions = IslandMotionTrace.takeActions()
            let actionPeak = actions.max() ?? 0
            let actionIntermediate = actions.filter { $0 > 0 && $0 < 1 }.count
            let passed = peak > target + 1 && intermediate > 2 && actionPeak > 1.01 && actionIntermediate > 2
            print("Actions: peak \(actionPeak), intermediate samples \(actionIntermediate)")
            print("\(passed ? "PASS" : "FAIL"): expanded height target \(target), peak \(peak), intermediate samples \(intermediate)")
            panel.orderOut(nil); panel.contentView = nil
            completion(passed)
        }
    }
    static func verifyPromotion(completion: @escaping (Bool) -> Void) {
        guard let display = IslandController.persistentScreen(for: .clockTimer) else { completion(false); return }
        let controller = IslandController()
        controller.targetScreen = display
        controller.floatingTopGap = 170
        controller.allowsExpandedCards = false
        controller.show(.preview(.volume), duration: nil, placement: .main)
        var original = CGRect.zero
        var intermediate = CGRect.zero
        let target = display.safeAreaInsets.top + 6
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            original = controller.panelFrames.first ?? .zero
            controller.moveFloatingPill(to: target)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
            controller.moveFloatingPill(to: target + 20)
            for _ in 0..<100 { controller.moveFloatingPill(to: target + 20) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.40) {
            intermediate = controller.panelFrames.first ?? .zero
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            let final = controller.panelFrames.first ?? .zero
            let distance = final.minY - original.minY
            let passed = abs(distance - (170 - target - 20)) < 1 &&
                intermediate.minY > original.minY && intermediate.minY < final.minY
            print("Intermediate movement: \(intermediate.minY - original.minY) pt")
            print("\(passed ? "PASS" : "FAIL"): floating window moved upward by \(final.minY - original.minY) pt; expected \(170 - target - 20) pt")
            controller.hide(immediately: true)
            completion(passed)
        }
    }
    static func verifyRouting(completion: @escaping (Bool) -> Void) {
        let coordinator = IslandCoordinator()
        var passed = true
        var timerPanels: [Int] = []
        var primaryPanels: [Int] = []
        var volumePanels: [Int] = []
        var keyboardPanels: [Int] = []
        let offline = Activity(.internetOffline, value: 0, label: "Internet", isPersistentIndicator: true)
        func check(_ value: Bool, _ label: String) {
            print("\(value ? "PASS" : "FAIL"): \(label)")
            passed = passed && value
        }
        coordinator.setPersistents([offline, .preview(.clockTimer)])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            check(coordinator.visiblePanelCount == 2, "Offline and timer have two persistent panels")
            timerPanels = coordinator.panelNumbers[.clockTimer] ?? []
            primaryPanels = coordinator.panelNumbers[.internetOffline] ?? []
            if let top = coordinator.panelFrames[.internetOffline]?.first,
               let timer = coordinator.panelFrames[.clockTimer]?.first {
                check(timer.maxY < top.minY + 7, "Timer pill sits below the primary status")
            } else { check(false, "Persistent stack has frames") }
            coordinator.show(.preview(.volume), duration: 5, placement: .all)
            volumePanels = coordinator.panelNumbers[.volume] ?? []
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            check(coordinator.visiblePanelCount == 1 + NSScreen.screens.count,
                  "Volume replaces offline and leaves the lower timer")
            check(coordinator.panelFrames[.internetOffline] == nil,
                  "Offline yields the primary slot")
            check(primaryPanels.allSatisfy { volumePanels.contains($0) },
                  "Volume uses the original primary window")
            coordinator.show(.preview(.brightness), duration: 0.6, placement: .all)
            check(coordinator.panelNumbers[.brightness] == volumePanels && coordinator.panelFrames[.volume] == nil,
                  "Brightness smoothly replaces volume in the same windows")
            check(coordinator.panelNumbers[.clockTimer] == timerPanels,
                  "Lower timer keeps its window during replacements")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.1) {
            check(coordinator.visiblePanelCount == 2 && coordinator.panelFrames[.brightness] == nil && coordinator.panelFrames[.volume] == nil,
                  "Expiry restores offline without reviving the replaced volume")
            check(coordinator.panelNumbers[.internetOffline] == primaryPanels,
                  "Offline restores in the same primary window")
            check(coordinator.panelNumbers[.clockTimer] == timerPanels,
                  "Timer stays in its lower window after expiry")
            coordinator.show(.preview(.capsLock), duration: 0.3, placement: .all)
            check(coordinator.panelFrames[.internetOffline] == nil &&
                  coordinator.panelNumbers[.capsLock]?.contains(where: { primaryPanels.contains($0) }) == true,
                  "Caps Lock interrupts offline in the primary window")
            check(coordinator.panelNumbers[.clockTimer] == timerPanels,
                  "Caps Lock leaves the lower timer untouched")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.7) {
            check(coordinator.panelFrames[.capsLock] == nil &&
                  coordinator.panelNumbers[.internetOffline] == primaryPanels,
                  "Offline returns when the Caps Lock interruption expires")
            coordinator.setPersistents([.preview(.clockTimer)])
            check(coordinator.panelNumbers[.clockTimer] == timerPanels,
                  "Reconnect promotes the existing timer window to primary")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            check(coordinator.visiblePanelCount == 1, "Timer alone occupies only the primary slot")
            coordinator.show(.preview(.volume), duration: 0.4, placement: .all)
            check(coordinator.panelFrames[.clockTimer] == nil,
                  "Volume temporarily replaces a lone timer")
            check(timerPanels.allSatisfy { coordinator.panelNumbers[.volume]?.contains($0) == true },
                  "Timer replacement reuses the promoted primary window")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) {
            check(coordinator.visiblePanelCount == 1 && coordinator.panelNumbers[.clockTimer] == timerPanels,
                  "Timer returns after the brief alert expires")
            coordinator.hide(immediately: true)
            check(coordinator.visiblePanelCount == 0, "Stop removes all panels and deadlines")
            coordinator.show(Activity(keyboardBrightness: 0.025), duration: 0.65, placement: .main)
            keyboardPanels = coordinator.panelNumbers[.keyboardBrightness] ?? []
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.95) {
            coordinator.show(Activity(keyboardBrightness: 0.125), duration: 0.65, placement: .main)
            check(!keyboardPanels.isEmpty && coordinator.panelNumbers[.keyboardBrightness] == keyboardPanels,
                  "Keyboard brightness repeat updates the same overlay")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.35) {
            check(coordinator.panelNumbers[.keyboardBrightness] == keyboardPanels,
                  "Keyboard brightness stays visible past the first change's deadline")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6.5) {
            check(coordinator.visiblePanelCount == 0, "Keyboard overlay dismisses after the last change")
            completion(passed)
        }
    }
    static func verifyPersistence(completion: @escaping (Bool) -> Void) {
        let controller = IslandController()
        var schedule = ActivitySchedule()
        var passed = true
        func check(_ condition: Bool, _ label: String) {
            print("\(condition ? "PASS" : "FAIL"): \(label)")
            passed = passed && condition
        }
        schedule.setPersistent(.preview(.capsLock))
        controller.onTemporaryExpired = {
            schedule.expire(at: ProcessInfo.processInfo.systemUptime)
            if let activity = schedule.persistent {
                let panels = controller.visiblePanelCount
                let relocating = controller.persistentTargetChanged(for: .capsLock)
                controller.transition(to: activity, placement: .main)
                check((controller.presentation.expanded || relocating) && !controller.presentation.closing && controller.visiblePanelCount == panels,
                      "Return morph preserves its shell, or moves to the persistent display")
            }
            else { controller.hide() }
        }
        controller.show(.preview(.capsLock), duration: nil, placement: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            check(controller.presentation.expanded && controller.currentFeature == .capsLock, "Caps Lock remains expanded")
            schedule.present(.preview(.volume), duration: 0.4, now: ProcessInfo.processInfo.systemUptime)
            controller.show(.preview(.volume), duration: 0.4, placement: .main)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            check(controller.currentFeature == .volume, "Temporary volume replaces Caps Lock")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
            check(controller.currentFeature == .capsLock && controller.presentation.expanded, "Caps Lock returns after expiry")
            controller.transition(to: .preview(.capsLock), placement: .main)
            schedule.setPersistent(nil)
            controller.hide()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            check(controller.currentFeature == nil && controller.visiblePanelCount == 0, "Turning off cancels an in-flight return")
            controller.transition(to: .preview(.capsLock), placement: .main)
            controller.show(.preview(.brightness), duration: nil, placement: .main)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.3) {
            check(controller.currentFeature == .brightness && controller.presentation.expanded, "New activity cancels an in-flight return")
            controller.hide(immediately: true)
            completion(passed)
        }
    }
    /// Closes and presses again within 0.2 s, in the middle of every movement. Nothing may wait, jump or be left lying around.
    static func verifyInterruption(completion: @escaping (Bool) -> Void) {
        var passed = true
        func check(_ condition: Bool, _ label: String) { print("\(condition ? "PASS" : "FAIL"): \(label)"); passed = passed && condition }
        func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        /// The largest step between two drawn pictures, as a part of the whole way.
        func largestStep(_ values: [Double]) -> Double {
            guard let low = values.min(), let high = values.max(), high > low else { return 0 }
            return zip(values, values.dropFirst()).map { abs($0 - $1) }.max()! / (high - low)
        }
        Task { @MainActor in
            IslandMotionTrace.enabled = true
            for notch in [true, false] { for delay in [0.05, 0.12, 0.2, 0.35] {
                let island = IslandController(), name = "\(notch ? "notch" : "pill"), again after \(delay) s"
                island.show(.preview(.volume), duration: nil, placement: .main, previewNotch: notch); await wait(1)
                let window = island.panelNumbers
                _ = IslandMotionTrace.take()
                island.hide()
                check(island.letsClicksThrough, "\(name): clicks reach the app below as soon as it closes")
                await wait(delay)
                island.show(.preview(.brightness), duration: nil, placement: .main, previewNotch: notch)
                check(island.presentation.expanded && !island.presentation.closing && island.panelNumbers == window, "\(name): opens at once, in the same window")
                await wait(0.9)
                let way = IslandMotionTrace.take()
                check(abs((way.last ?? 0) - 1) < 0.05, "\(name): ends fully open, lowest \(String(format: "%.2f", way.min() ?? 0)), largest step \(String(format: "%.2f", largestStep(way))) of \(way.count)")
                check(island.visiblePanelCount == 1 && island.currentFeature == .brightness, "\(name): the old closing takes nothing away")
                island.hide(); await wait(0.05); island.hide(); await wait(0.8)
                check(island.visiblePanelCount == 0, "\(name): closed twice, it is gone")
            } }
            let file = AirDropMonitor.Transfer(id: "1", title: "Example.pdf", urls: [URL(fileURLWithPath: "/System/Library/CoreServices/SystemVersion.plist")])
            let received = Activity.preview(.airDrop)
            for delay in [0.05, 0.15, 0.3, 0.5] { for other in [false, true] {
                let island = IslandController(), name = "card, \(other ? "volume" : "the card again") after \(delay) s"
                let drop = AirDropMonitor(example: file); island.airDrop = drop
                island.targetScreen = IslandController.persistentScreen(for: .airDrop)
                island.show(received, duration: nil, placement: .main); await wait(1)
                check(!island.letsClicksThrough, "\(name): the open card takes clicks")
                island.hide()
                await wait(delay)
                check(delay < 0.3 || island.letsClicksThrough, "\(name): clicks reach the app below")
                island.show(other ? .preview(.volume) : received, duration: nil, placement: .main)
                check(island.presentation.expanded, "\(name): turns round at once")
                if other { check(island.presentation.compactReturn?.feature == .volume || island.presentation.activity?.feature == .volume, "\(name): volume shows at once") }
                else { check(!island.letsClicksThrough && !island.presentation.closing, "\(name): its buttons work at once") }
                await wait(0.9)
                check(island.visiblePanelCount == 1 && island.currentFeature == (other ? .volume : .airDrop) && island.letsClicksThrough == other, "\(name): the last press counts")
                island.hide(immediately: true)
            } }
            let opening = IslandController()
            opening.show(.preview(.volume), duration: nil, placement: .main, previewNotch: true); await wait(0.1)
            opening.hide(); await wait(0.8)
            check(opening.visiblePanelCount == 0, "Closed while it is still opening, it is gone")
            completion(passed)
        }
    }
    static func verifyMotion(completion: @escaping () -> Void) {
        let controller = IslandController()
        IslandMotionTrace.enabled = true
        controller.show(Activity(.volume, value: 100), duration: 0.9, placement: .main, previewNotch: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) {
            let values = IslandMotionTrace.take()
            print("Expansion samples: \(values.count); min: \(values.min() ?? -1); max: \(values.max() ?? -1); intermediate: \(values.filter { $0 > 0 && $0 < 1 }.count)")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            let values = IslandMotionTrace.take()
            print("Collapse samples: \(values.count); min: \(values.min() ?? -1); max: \(values.max() ?? -1); intermediate: \(values.filter { $0 > 0 && $0 < 1 }.count)")
            controller.hide(immediately: true)
            IslandMotionTrace.enabled = false
            completion()
        }
    }
    static func render(to directory: String) throws {
        let destination = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        try renderAppearanceMatrix(to: destination)
        for notched in [true, false] {
            for dark in [true, false] {
                let geometry = IslandGeometry(safeTop: notched ? 38 : 0, notchWidth: notched ? 220 : 0, referenceHeight: 38)
                let content = VStack(spacing: 20) {
                    ForEach([Feature.volume, .brightness, .charging, .powerDisconnected, .chargeTarget, .lowPowerMode, .capsLock, .internetOffline, .internetOnline, .hotspot, .wifi, .bluetooth], id: \.self) { feature in
                        IslandSurface(activity: Activity(feature, value: 100, label: feature == .chargeTarget ? "Fully charged" : Activity.preview(feature).label, isBoosted: feature == .brightness),
                                      geometry: geometry)
                            .frame(width: 540, height: 50, alignment: .top)
                    }
                }
                .padding(20)
                .background(dark ? Color.black : Color(white: 0.95))
                let renderer = ImageRenderer(content: content)
                renderer.scale = 2
                guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                      let bitmap = NSBitmapImageRep(data: tiff), let png = bitmap.representation(using: .png, properties: [:]) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                let name = "\(notched ? "notch" : "pill")-\(dark ? "dark" : "light").png"
                try png.write(to: destination.appendingPathComponent(name))
                let stackActivities = [
                    Activity(.internetOffline, value: 0, label: "Internet", isPersistentIndicator: true),
                    Activity(.clockTimer, value: 0, label: "Timer", remainingSeconds: 119)
                ]
                let pillGeometry = IslandGeometry(safeTop: 0, notchWidth: 0, referenceHeight: 38)
                let stack = VStack(spacing: 10) {
                    ForEach(Array(stackActivities.enumerated()), id: \.offset) { index, activity in
                        IslandSurface(activity: activity, geometry: index == 0 ? geometry : pillGeometry)
                            .frame(width: 540, height: 39, alignment: .top)
                    }
                }.padding(24).background(dark ? Color.black : Color(white: 0.95))
                    .transaction { $0.animation = nil; $0.disablesAnimations = true }
                let stackRenderer = ImageRenderer(content: stack)
                stackRenderer.scale = 2
                guard let stackImage = stackRenderer.nsImage, let stackTiff = stackImage.tiffRepresentation,
                      let stackBitmap = NSBitmapImageRep(data: stackTiff),
                      let stackPNG = stackBitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
                try stackPNG.write(to: destination.appendingPathComponent("stack-\(name)"))
                let stage = DisplayPreviewScene(activity: Activity(.brightness, value: 100, isBoosted: true),
                                                notched: notched, blackBackground: dark, animate: false)
                    .frame(width: 520).padding(14).background(Color(nsColor: .windowBackgroundColor))
                    .environment(\.colorScheme, .dark)
                    .transaction { $0.animation = nil; $0.disablesAnimations = true }
                let stageRenderer = ImageRenderer(content: stage)
                stageRenderer.scale = 2
                guard let stageImage = stageRenderer.nsImage, let stageTiff = stageImage.tiffRepresentation,
                      let stageBitmap = NSBitmapImageRep(data: stageTiff),
                      let stagePNG = stageBitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
                try stagePNG.write(to: destination.appendingPathComponent("display-preview-\(name)"))
            }
        }
    }
    private static func renderAppearanceMatrix(to destination: URL) throws {
        var options = Preferences()
        options.features[.clockTimer] = FeaturePreference(showProgressBar: true)
        options.showAirPodsCaseBattery = true
        options.features[.airPodsLowBattery] = FeaturePreference(enabled: true)
        options.features[.airPodsCaseLowBattery] = FeaturePreference(enabled: true)
        var filled = Preferences()
        filled.fillBatteryBarToTarget = true
        filled.chargeTarget = 80
        let rows: [(String, Activity)] = [
            ("Volume · 0%", Activity(.volume, value: 0)),
            ("Volume · 65%", Activity(.volume, value: 65)),
            ("Volume · 100%", Activity(.volume, value: 100)),
            ("Volume · bar off", Activity(.volume, value: 65, showsProgressBar: false)),
            ("Display brightness", Activity(.brightness, value: 65)),
            ("Vivid brightness", Activity(.brightness, value: 100, isBoosted: true)),
            ("Keyboard brightness", Activity.preview(.keyboardBrightness)),
            ("Charging", Activity.preview(.charging)),
            ("Power disconnected", Activity.preview(.powerDisconnected)),
            ("Charge target", Activity.preview(.chargeTarget)),
            ("Low battery", Activity.preview(.lowBattery)),
            ("Low Power Mode", Activity.preview(.lowPowerMode)),
            ("Timer · bar on", Activity.preview(.clockTimer, preferences: options)),
            ("Timer · paused / long", Activity(.clockTimer, value: 0, isActive: false, remainingSeconds: 359999, totalDurationSeconds: 400000, showsProgressBar: true)),
            ("Timer · bar off", Activity.preview(.clockTimer)),
            ("AirPods · case on", Activity.preview(.airPods, preferences: options)),
            ("AirPods · case off", Activity.preview(.airPods)),
            ("AirPods · case unavailable", Activity(.airPods, value: 75, symbol: "airpodspro", showsAirPodsCaseBattery: true)),
            ("AirPods · earbuds unavailable", Activity(.airPods, value: 0, symbol: "airpodspro", showsPercentage: false, caseBatteryPercentage: 100, showsAirPodsCaseBattery: true)),
            ("AirPods · earbuds low", Activity(.airPods, value: 15, symbol: "airpodspro", caseBatteryPercentage: 82).applying(ActivityAppearance(options))),
            ("AirPods · case low", Activity(.airPods, value: 75, symbol: "airpodspro", caseBatteryPercentage: 10).applying(ActivityAppearance(options))),
            ("AirPods low battery", Activity.preview(.airPodsLowBattery, preferences: options)),
            ("AirPods case low battery", Activity.preview(.airPodsCaseLowBattery, preferences: options)),
            ("Charging 40% · fill at 80%", Activity(.charging, value: 40).applying(ActivityAppearance(filled))),
            ("Charge target 80% · fill at 80%", Activity(.chargeTarget, value: 80, label: "Target reached").applying(ActivityAppearance(filled))),
            ("On battery 92% · fill at 80%", Activity(.powerDisconnected, value: 92, label: "On battery").applying(ActivityAppearance(filled)))
        ]
        for notched in [true, false] {
            let geometry = IslandGeometry(safeTop: notched ? 38 : 0, notchWidth: notched ? 220 : 0, referenceHeight: 38)
            let content = VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.0).font(.system(size: 10)).foregroundStyle(.secondary)
                        IslandSurface(activity: row.1, geometry: geometry)
                            .frame(width: 600, height: 50, alignment: .top)
                    }
                }
            }.padding(20).background(Color(white: 0.12)).environment(\.colorScheme, .dark)
                .transaction { $0.animation = nil; $0.disablesAnimations = true }
            try writePNG(content, to: destination.appendingPathComponent("appearance-\(notched ? "notch" : "pill").png"))
            let stages = VStack(spacing: 20) {
                ForEach([Feature.keyboardBrightness, .airPods, .clockTimer, .dateTime], id: \.self) { feature in
                    DisplayPreviewScene(activity: Activity.preview(feature, preferences: options), notched: notched, blackBackground: false, animate: false)
                        .frame(width: 520)
                }
            }.padding(14).background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark)
                .transaction { $0.animation = nil; $0.disablesAnimations = true }
            try writePNG(stages, to: destination.appendingPathComponent("appearance-settings-\(notched ? "notch" : "pill").png"))
        }
    }
    private static func writePNG<V: View>(_ content: V, to url: URL) throws {
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff), let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: url)
    }
}

/// Uses the same row transform and shell clip as Clock and AirDrop without providers.
private struct ExpandedActionsMotionPreview: View {
    @ObservedObject var presentation: IslandPresentation
    let geometry: IslandGeometry
    var body: some View {
        VStack(spacing: 8) {
            Color.clear.frame(height: geometry.height)
            HStack(spacing: 10) {
                Capsule().fill(.gray)
                Capsule().fill(.orange)
            }
            .frame(height: 48).padding(.horizontal, 20)
            .modifier(ExpandedActionsEntrance(open: presentation.expanded && !presentation.closing))
        }
        .modifier(ExpandedIslandShell(presentation: presentation, geometry: geometry,
            width: 348, height: geometry.shellHeight + ClockAlertView.extraHeight, tint: .orange))
    }
}
