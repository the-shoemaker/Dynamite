import Foundation

public enum BluetoothCaseReport {
    private struct Report: Decodable {
        let SPBluetoothDataType: [Adapter]
    }
    private struct Adapter: Decodable {
        let device_connected: [[String: Device]]?
    }
    private struct Device: Decodable {
        let device_address: String?
        let device_batteryLevelCase: String?
    }

    public static func caseLevel(in data: Data, for address: String) -> Int? {
        guard let identity = normalized(address),
              let report = try? JSONDecoder().decode(Report.self, from: data) else { return nil }
        for adapter in report.SPBluetoothDataType {
            for row in adapter.device_connected ?? [] {
                for device in row.values where device.device_address.flatMap(normalized) == identity {
                    guard let battery = device.device_batteryLevelCase, battery.hasSuffix("%"),
                          let level = Int(battery.dropLast()), (0...100).contains(level) else { continue }
                    return level
                }
            }
        }
        return nil
    }

    private static func normalized(_ address: String) -> String? {
        let digits = address.replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "-", with: "")
        guard digits.utf8.count == 12, digits.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }) else { return nil }
        return digits.lowercased()
    }
}
