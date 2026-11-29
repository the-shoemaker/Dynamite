import AppKit
import Carbon
import IslandCore

/// Registers only the requested combinations. There is no global key listener
/// or additional Accessibility permission.
final class ActivityHotKeys: ObservableObject {
    @Published private(set) var unavailable: Set<Feature> = []
    var onPress: ((Feature) -> Void)?
    private var handler: EventHandlerRef?
    private var registered: [Feature: EventHotKeyRef] = [:]
    private var held: Set<Feature> = []
    private var bindings: [Feature: ActivityShortcut] = [:]
    private var recording = false
    private static let signature: OSType = 0x44796E6D // Dynm

    func configure(_ next: [Feature: ActivityShortcut]) {
        guard next.count != bindings.count || next.contains(where: { feature, shortcut in
            bindings[feature]?.conflicts(with: shortcut) != true
        }) else { return }
        bindings = next
        if !recording { registerBindings() }
    }
    func setRecording(_ value: Bool) {
        guard value != recording else { return }
        recording = value
        if value { unregisterAll() }
        else { registerBindings() }
    }
    func canRegister(_ shortcut: ActivityShortcut) -> Bool {
        guard shortcut.isValid, let ref = register(shortcut, id: 0) else { return false }
        UnregisterEventHotKey(ref)
        return true
    }
    private func registerBindings() {
        unregisterAll()
        guard !bindings.isEmpty else { unavailable = []; return }
        guard installHandler() else { unavailable = Set(bindings.keys); return }
        var failed = Set<Feature>()
        for (index, feature) in Feature.allCases.enumerated() {
            guard let binding = bindings[feature] else { continue }
            if let ref = register(binding, id: UInt32(index + 1)) { registered[feature] = ref }
            else { failed.insert(feature) }
        }
        unavailable = failed
    }
    private func unregisterAll() {
        registered.values.forEach { _ = UnregisterEventHotKey($0) }
        registered.removeAll()
        held.removeAll()
    }
    private func installHandler() -> Bool {
        if handler != nil { return true }
        let events = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                      EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<ActivityHotKeys>.fromOpaque(context).takeUnretainedValue()
            return owner.receive(event)
        }, events.count, events, Unmanaged.passUnretained(self).toOpaque(), &handler)
        return result == noErr
    }
    private func receive(_ event: EventRef) -> OSStatus {
        var id = EventHotKeyID()
        guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
              id.signature == Self.signature, id.id > 0, id.id <= Feature.allCases.count else { return OSStatus(eventNotHandledErr) }
        let feature = Feature.allCases[Int(id.id) - 1]
        if GetEventKind(event) == UInt32(kEventHotKeyReleased) { held.remove(feature) }
        else if registered[feature] != nil, held.insert(feature).inserted { onPress?(feature) }
        return noErr
    }
    private func register(_ shortcut: ActivityShortcut, id: UInt32) -> EventHotKeyRef? {
        let flags: [(UInt8, Int)] = [(ActivityShortcut.command, cmdKey), (ActivityShortcut.option, optionKey),
                                    (ActivityShortcut.control, controlKey), (ActivityShortcut.shift, shiftKey)]
        let modifiers = flags.reduce(UInt32(0)) { $0 | (shortcut.modifiers & $1.0 == 0 ? 0 : UInt32($1.1)) }
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(shortcut.keyCode), modifiers,
            EventHotKeyID(signature: Self.signature, id: id), GetApplicationEventTarget(),
            OptionBits(kEventHotKeyExclusive), &ref)
        return status == noErr ? ref : nil
    }
    deinit {
        unregisterAll()
        if let handler { RemoveEventHandler(handler) }
    }
}
