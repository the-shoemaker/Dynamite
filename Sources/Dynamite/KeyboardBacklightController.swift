import Foundation
import ObjectiveC
import IslandCore
import Darwin

protocol KeyboardBacklightAccess: AnyObject {
    func keyboards() -> [UInt64]
    func brightness(_ keyboard: UInt64) -> Float?
    func setBrightness(_ value: Float, keyboard: UInt64) -> Bool
    func observe(_ keyboard: UInt64, changed: @escaping () -> Void) -> Bool
    func stopObserving()
}

/// Shares the serial hardware worker with volume/display brightness. Notifications
/// are coalesced; there is no idle timer or read-triggered animation loop.
final class KeyboardBacklightController {
    var onChange: ((Activity) -> Void)?
    private let access: any KeyboardBacklightAccess
    private var raycast: RaycastKeyboardBrightness?
    var usesRaycast: Bool { raycast != nil } // Hardware queue after start.
    /// Hardware queue. Replaces the helper and restarts monitoring if it was running.
    func replaceRaycast(_ helper: RaycastKeyboardBrightness?) {
        let running = queue
        if running != nil { stop() }
        raycast = helper
        if let running { start(on: running) }
    }
    private var queue: DispatchQueue?
    private var generation = UUID()
    private var pending: DispatchWorkItem?
    private var keyboard: UInt64?
    private var lastLevel: Float?
    init(access: any KeyboardBacklightAccess = SystemKeyboardBacklightAccess(), raycast: RaycastKeyboardBrightness? = .installed()) {
        self.access = access
        self.raycast = raycast
    }
    func start(on queue: DispatchQueue) {
        guard self.queue == nil else { return }
        self.queue = queue
        generation = UUID()
        raycast?.start(on: queue) { [weak self] level in self?.onChange?(Activity(keyboardBrightness: level)) }
        guard let keyboard = access.keyboards().first else { return }
        self.keyboard = keyboard
        if raycast == nil { lastLevel = Self.valid(access.brightness(keyboard)) }
        let token = generation
        _ = access.observe(keyboard) { [weak self] in
            queue.async {
                guard let self, self.queue != nil, self.generation == token, self.pending == nil else { return }
                let work = DispatchWorkItem { [weak self] in
                    guard let self, self.queue != nil, self.generation == token else { return }
                    self.pending = nil
                    if let raycast = self.raycast {
                        raycast.nativeBrightnessChanged()
                        return
                    }
                    guard let value = Self.valid(self.access.brightness(keyboard)) else { return }
                    let prior = self.lastLevel
                    self.lastLevel = value
                    guard let prior, value != prior else { return }
                    self.onChange?(Activity(keyboardBrightness: Double(value)))
                }
                self.pending = work
                queue.asyncAfter(deadline: .now() + 0.03, execute: work)
            }
        }
    }
    func stop() {
        generation = UUID()
        pending?.cancel(); pending = nil
        raycast?.stop()
        access.stopObserving()
        keyboard = nil; lastLevel = nil; queue = nil
    }
    func currentActivity() -> Activity? {
        if let raycast { return raycast.currentLevel.map { Activity(keyboardBrightness: $0) } }
        guard let id = keyboard ?? access.keyboards().first, let value = Self.valid(access.brightness(id)) else { return nil }
        return Activity(keyboardBrightness: Double(value))
    }
    func adjust(_ key: MediaKey, fine: Bool) -> Bool {
        guard raycast == nil, key.feature == .keyboardBrightness,
              let id = keyboard ?? access.keyboards().first,
              let current = Self.valid(access.brightness(id)) else { return false }
        let target = min(1, max(0, current + key.direction / (fine ? 64 : 16)))
        guard target != current else { return true }
        guard access.setBrightness(target, keyboard: id),
              let checked = Self.valid(access.brightness(id)) else { return false }
        if keyboard == id { lastLevel = checked }
        if checked != current { onChange?(Activity(keyboardBrightness: Double(checked))) }
        return true
    }
    private static func valid(_ value: Float?) -> Float? {
        guard let value, value.isFinite, (0...1).contains(value) else { return nil }
        return value
    }
}

/// CoreBrightness is optional. Validate every Objective-C ABI before invoking it;
/// unsupported keyboards/OS versions leave the original media-key event to macOS.
final class SystemKeyboardBacklightAccess: KeyboardBacklightAccess {
    private lazy var client: NSObject? = {
        guard dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY | RTLD_LOCAL) != nil,
              let type = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else { return nil }
        return type.init()
    }()
    private var callback: (@convention(block) () -> Void)?
    private func method<T>(_ name: String, encoding: String, as type: T.Type) -> T? {
        guard let client, let method = class_getInstanceMethod(Swift.type(of: client), NSSelectorFromString(name)),
              let raw = method_getTypeEncoding(method), String(cString: raw) == encoding else { return nil }
        return unsafeBitCast(method_getImplementation(method), to: T.self)
    }
    func keyboards() -> [UInt64] {
        typealias Copy = @convention(c) (AnyObject, Selector) -> Unmanaged<AnyObject>?
        let name = "copyKeyboardBacklightIDs"
        guard let client, let copy = method(name, encoding: "@16@0:8", as: Copy.self),
              let raw = copy(client, NSSelectorFromString(name))?.takeRetainedValue() else { return [] }
        return (raw as? [NSNumber] ?? []).map(\.uint64Value).sorted()
    }
    func brightness(_ keyboard: UInt64) -> Float? {
        typealias Get = @convention(c) (AnyObject, Selector, UInt64) -> Float
        let name = "brightnessForKeyboard:"
        guard let client, let get = method(name, encoding: "f24@0:8Q16", as: Get.self) else { return nil }
        return get(client, NSSelectorFromString(name), keyboard)
    }
    func setBrightness(_ value: Float, keyboard: UInt64) -> Bool {
        typealias Set = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool
        let name = "setBrightness:forKeyboard:"
        guard let client, let set = method(name, encoding: "B28@0:8f16Q20", as: Set.self) else { return false }
        return set(client, NSSelectorFromString(name), value, keyboard)
    }
    func observe(_ keyboard: UInt64, changed: @escaping () -> Void) -> Bool {
        typealias Register = @convention(c) (AnyObject, Selector, NSArray, UInt64, @convention(block) () -> Void) -> Void
        let name = "registerNotificationForKeys:keyboardID:block:"
        guard let client, let register = method(name, encoding: "v40@0:8@16Q24@?32", as: Register.self),
              method("unregisterKeyboardNotificationBlock", encoding: "v16@0:8", as: (@convention(c) (AnyObject, Selector) -> Void).self) != nil else { return false }
        // The payload is deliberately ignored. Read back the real level on our
        // hardware queue instead of depending on a private notification schema.
        let block: @convention(block) () -> Void = { changed() }
        callback = block
        register(client, NSSelectorFromString(name), ["KeyboardBacklightBrightness"] as NSArray, keyboard, block)
        return true
    }
    func stopObserving() {
        guard callback != nil else { return }
        typealias Unregister = @convention(c) (AnyObject, Selector) -> Void
        let name = "unregisterKeyboardNotificationBlock"
        if let client, let unregister = method(name, encoding: "v16@0:8", as: Unregister.self) {
            unregister(client, NSSelectorFromString(name))
        }
        callback = nil
    }
    deinit { stopObserving() }
}
