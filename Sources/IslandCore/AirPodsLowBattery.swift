import Foundation

/// AirPods low-battery warnings fire once when a level falls to or below the
/// threshold while connected. A level that is already low when the AirPods
/// connect is shown in red on the connection activity instead.
public enum AirPodsLowBattery {
    public enum Part: Equatable { case earbuds, chargingCase }
    public struct Levels: Equatable {
        public var earbuds: Int?
        public var chargingCase: Int?
        public init(earbuds: Int?, chargingCase: Int?) {
            self.earbuds = earbuds
            self.chargingCase = chargingCase
        }
    }

    public static func activity(_ part: Part, level: Int, symbol: String) -> Activity {
        switch part {
        case .earbuds:
            return Activity(.airPodsLowBattery, value: level, label: String(localized: "AirPods low"), symbol: symbol)
        case .chargingCase:
            return Activity(.airPodsCaseLowBattery, value: level, label: String(localized: "Case low"),
                            symbol: symbol == "airpods" ? "airpods.chargingcase" : "airpodspro.chargingcase.wireless")
        }
    }

    /// Remembers the last known levels per device. Unavailable readings (an
    /// earbud in the case, a closed case) keep the previous level.
    public struct Watch {
        private var levels: [String: Levels] = [:]
        public init() {}
        public var isEmpty: Bool { levels.isEmpty }
        public var devices: [String] { Array(levels.keys) }
        /// Records a baseline without warning (on connection).
        public mutating func start(_ device: String, _ next: Levels) {
            levels[device] = merged(levels[device], next)
        }
        public mutating func forget(_ device: String) { levels.removeValue(forKey: device) }
        public mutating func reset() { levels.removeAll() }
        /// The parts that just crossed their threshold (nil: that warning is off).
        public mutating func consume(_ device: String, _ next: Levels, earbuds: Int?, chargingCase: Int?) -> [(Part, Int)] {
            guard let old = levels[device] else { return [] }
            levels[device] = merged(old, next)
            func crossed(_ before: Int?, _ after: Int?, _ threshold: Int?) -> Int? {
                guard let before, let after, let threshold, before > threshold, after <= threshold else { return nil }
                return after
            }
            var result: [(Part, Int)] = []
            if let level = crossed(old.earbuds, next.earbuds, earbuds) { result.append((.earbuds, level)) }
            if let level = crossed(old.chargingCase, next.chargingCase, chargingCase) { result.append((.chargingCase, level)) }
            return result
        }
        private func merged(_ old: Levels?, _ next: Levels) -> Levels {
            Levels(earbuds: next.earbuds ?? old?.earbuds, chargingCase: next.chargingCase ?? old?.chargingCase)
        }
    }
}
