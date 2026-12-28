import Foundation

public enum ActivityDuration {
    public static let steps: [Double] = [0.5, 1, 2, 3, 4, 5, 7, 10, 15, 20, 30, 50, 60, 120, 300, 600, 1800, 3600]
    public static func validated(_ seconds: Double) -> Double {
        seconds.isFinite ? min(3600, max(0.5, seconds)) : 2
    }
    public static func index(for seconds: Double) -> Double {
        Double(steps.indices.min(by: { abs(steps[$0] - seconds) < abs(steps[$1] - seconds) }) ?? 2)
    }
    public static func seconds(at index: Double) -> Double {
        guard index.isFinite else { return 2 }
        return steps[Int(min(Double(steps.count - 1), max(0, index.rounded())))]
    }
    public static func label(_ seconds: Double, compact: Bool = false) -> String {
        let value = validated(seconds)
        func number(_ amount: Double) -> String { amount.formatted(.number.grouping(.never).precision(.fractionLength(0...2))) }
        if value >= 3600 && value.truncatingRemainder(dividingBy: 3600) == 0 {
            let hours = number(value / 3600)
            return compact ? hours + " h" : value == 3600 ? String(localized: "1 hour") : String(localized: "\(hours) hours")
        }
        if value >= 60 && value.truncatingRemainder(dividingBy: 60) == 0 {
            let minutes = number(value / 60)
            return compact ? minutes + " min" : value == 60 ? String(localized: "1 minute") : String(localized: "\(minutes) minutes")
        }
        let seconds = number(value)
        return compact ? seconds + " s" : value == 1 ? String(localized: "1 second") : String(localized: "\(seconds) seconds")
    }
}
