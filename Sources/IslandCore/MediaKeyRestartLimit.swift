import Foundation

/// Reconnecting the media-key listener is allowed three times an hour. If the
/// system keeps disabling it, macOS keeps handling the keys itself.
public struct MediaKeyRestartLimit {
    private var times: [TimeInterval] = []
    public init() {}
    public mutating func allow(at now: TimeInterval) -> Bool {
        times.removeAll { now - $0 >= 3600 }
        guard times.count < 3 else { return false }
        times.append(now)
        return true
    }
}
