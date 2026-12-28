import SwiftUI
import IslandCore

private typealias ShortcutState<Value> = SwiftUI.State<Value>

struct ShortcutsPage: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var hotKeys: ActivityHotKeys
    let availableFeatures: [Feature]
    @ShortcutState<Feature?> private var recording = nil
    @ShortcutState<String?> private var error = nil

    private var assigned: [Feature] {
        availableFeatures.filter { settings.preferences.activityShortcuts[$0.rawValue] != nil || recording == $0 }
    }
    private var unassigned: [Feature] { availableFeatures.filter { !assigned.contains($0) } }

    var body: some View {
        PartPage("Shortcuts") {
            PartCard("Activity shortcuts", icons: true) {
                ForEach(assigned) { row($0).partSpot("shortcut/" + $0.rawValue) }
                HStack(spacing: 12) {
                    Image(systemName: "plus").font(.system(size: 15)).frame(width: PartStyle.icon).accessibilityHidden(true)
                    if assigned.isEmpty { Text("No shortcuts yet").foregroundStyle(.secondary) } else { Text("Another shortcut") }
                    Spacer(minLength: 0)
                    Menu("Add shortcut") {
                        ForEach(unassigned) { feature in
                            Button { begin(feature) } label: { Label(feature.title, systemImage: feature.symbol) }
                        }
                    }
                    .fixedSize().disabled(unassigned.isEmpty)
                }
                .partSpot("shortcut/add")
            }
        }
        .onDisappear(perform: stopRecording)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in stopRecording() }
    }

    private func row(_ feature: Feature) -> some View {
        let shortcut = settings.preferences.activityShortcuts[feature.rawValue]
        return HStack(spacing: 8) {
            Group {
                if feature == .bluetooth { BluetoothGlyph().frame(width: 17, height: 17) }
                else { Image(systemName: feature.symbol).font(.system(size: 15)) }
            }
            .frame(width: PartStyle.icon).padding(.trailing, 4).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(feature.title)
                Group {
                    if recording == feature, let error { Text(error).foregroundStyle(.red) }
                    else if !settings.preferences.preference(for: feature).enabled { Text("Activity turned off") }
                    else if hotKeys.unavailable.contains(feature) { Text("Shortcut unavailable") }
                }
                .font(.partSmall).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if recording == feature {
                Text("Press shortcut").foregroundStyle(.secondary)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                    .background { ShortcutKeyCapture { record($0, for: feature) } }
                Button("Cancel", action: stopRecording)
            } else if let shortcut {
                durationPicker(for: feature)
                Button(shortcut.label) { begin(feature) }
                    .font(.system(.callout, design: .monospaced))
                    .accessibilityLabel("Change \(feature.title) shortcut")
                    .accessibilityValue(shortcut.label)
            }
            if shortcut != nil {
                Button {
                    settings.preferences.activityShortcuts.removeValue(forKey: feature.rawValue)
                    if recording == feature { stopRecording() }
                } label: {
                    Image(systemName: "minus.circle").foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Remove shortcut")
                .accessibilityLabel("Remove \(feature.title) shortcut")
            }
        }
    }

    private func durationPicker(for feature: Feature) -> some View {
        let defaultDuration = settings.preferences.preference(for: feature).duration
        return Picker("Duration", selection: Binding<Double?>(get: {
            settings.preferences.activityShortcuts[feature.rawValue]?.durationOverride
        }, set: { value in
            settings.preferences.activityShortcuts[feature.rawValue]?.durationOverride = value
        })) {
            Text("Default (\(ActivityDuration.label(defaultDuration, compact: true)))").tag(nil as Double?)
            Divider()
            ForEach(ActivityDuration.steps, id: \.self) { duration in
                Text(ActivityDuration.label(duration)).tag(Optional(duration))
            }
        }
        .pickerStyle(.menu).labelsHidden().fixedSize()
        .accessibilityLabel("\(feature.title) shortcut duration")
    }

    private func begin(_ feature: Feature) {
        error = nil
        hotKeys.setRecording(true)
        recording = feature
    }

    private func stopRecording() {
        guard recording != nil else { return }
        recording = nil
        error = nil
        hotKeys.setRecording(false)
    }

    private func record(_ event: NSEvent, for feature: Feature) {
        guard recording == feature, !event.isARepeat else { return }
        if event.keyCode == 53 { stopRecording(); return }
        let flags: [(NSEvent.ModifierFlags, UInt8)] = [(.command, ActivityShortcut.command), (.option, ActivityShortcut.option),
                                                       (.control, ActivityShortcut.control), (.shift, ActivityShortcut.shift)]
        let modifiers = flags.reduce(UInt8(0)) { $0 | (event.modifierFlags.contains($1.0) ? $1.1 : 0) }
        let shortcut = ActivityShortcut(keyCode: event.keyCode, modifiers: modifiers, keyLabel: Self.keyLabel(event),
            durationOverride: settings.preferences.activityShortcuts[feature.rawValue]?.durationOverride)
        guard shortcut.isValid else { error = String(localized: "Use a key with Command, Control, or Option."); return }
        if let conflict = availableFeatures.first(where: {
            $0 != feature && settings.preferences.activityShortcuts[$0.rawValue]?.conflicts(with: shortcut) == true
        }) {
            error = String(localized: "Already assigned to \(conflict.title).")
            return
        }
        guard hotKeys.canRegister(shortcut) else { error = String(localized: "That shortcut is in use. Try another."); return }
        settings.preferences.activityShortcuts[feature.rawValue] = shortcut
        stopRecording()
    }

    private static func keyLabel(_ event: NSEvent) -> String {
        let named: [UInt16: String] = [36: "↩", 48: "⇥", 49: String(localized: "Space", comment: "Key"), 51: "⌫", 117: "⌦",
                                      115: "Home", 119: "End", 116: "Page Up", 121: "Page Down",
                                      123: "←", 124: "→", 125: "↓", 126: "↑", 76: "Enter"]
        if let label = named[event.keyCode] { return label }
        let functionKeys: [UInt16] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111,
                                      105, 107, 113, 106, 64, 79, 80, 90]
        if let index = functionKeys.firstIndex(of: event.keyCode) { return "F\(index + 1)" }
        let characters = event.charactersIgnoringModifiers ?? ""
        return characters.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }
            ? characters.uppercased() : ""
    }
}

private struct ShortcutKeyCapture: NSViewRepresentable {
    let onKey: (NSEvent) -> Void
    func makeNSView(context: Context) -> KeyView { KeyView() }
    func updateNSView(_ view: KeyView, context: Context) { view.onKey = onKey }
    final class KeyView: NSView {
        var onKey: ((NSEvent) -> Void)?
        override var acceptsFirstResponder: Bool { true }
        override func viewDidMoveToWindow() {
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                window.makeFirstResponder(self)
            }
        }
        override func keyDown(with event: NSEvent) { onKey?(event) }
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard window?.firstResponder === self, event.type == .keyDown else { return false }
            onKey?(event)
            return true
        }
    }
}
