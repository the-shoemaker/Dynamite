import Foundation

public struct ActivityShortcut: Codable, Hashable, Sendable {
    public static let command: UInt8 = 1
    public static let option: UInt8 = 2
    public static let control: UInt8 = 4
    public static let shift: UInt8 = 8

    public let keyCode: UInt16
    public let modifiers: UInt8
    public let keyLabel: String
    public var durationOverride: Double?
    public init(keyCode: UInt16, modifiers: UInt8, keyLabel: String, durationOverride: Double? = nil) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel
        self.durationOverride = durationOverride.map(ActivityDuration.validated)
    }
    public var isValid: Bool {
        keyCode <= 127 && keyCode != 53 && modifiers < 16 && modifiers & 7 != 0 &&
            !keyLabel.isEmpty && keyLabel.count <= 12 && !keyLabel.contains(where: \.isNewline)
    }
    public func conflicts(with other: Self) -> Bool { keyCode == other.keyCode && modifiers == other.modifiers }
    public var label: String {
        let order: [(UInt8, String)] = [(Self.control, "⌃"), (Self.option, "⌥"), (Self.shift, "⇧"), (Self.command, "⌘")]
        return order.filter { modifiers & $0.0 != 0 }.map(\.1).joined() + keyLabel
    }
}

public enum DateTimeSchedule: String, Codable, CaseIterable, Identifiable {
    case off, hourly, interval

    public var id: Self { self }
    public var title: String {
        switch self {
        case .off: return "Off"
        case .hourly: return "Hourly"
        case .interval: return "Custom interval"
        }
    }
    public func next(after now: Date, minutes: Int, calendar: Calendar = .autoupdatingCurrent) -> Date? {
        switch self {
        case .off: return nil
        case .hourly: return calendar.dateInterval(of: .hour, for: now)?.end
        case .interval: return now.addingTimeInterval(Double(min(1440, max(1, minutes))) * 60)
        }
    }
}

public struct ActivityDateTime: Equatable {
    public let date: String
    public let time: String

    public init(_ instant: Date, calendar: Calendar = .autoupdatingCurrent) {
        let parts = calendar.dateComponents([.day, .month, .hour, .minute], from: instant)
        date = String(format: "%02d.%02d", parts.day ?? 0, parts.month ?? 0)
        time = String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
}
