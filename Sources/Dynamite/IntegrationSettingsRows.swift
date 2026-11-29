import SwiftUI

struct PermissionRow: View {
    let title: String
    let symbol: String
    let detail: String
    let status: String
    let granted: Bool
    var actionTitle: String = "Settings"
    let action: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 17)).foregroundStyle(.secondary).frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 9) {
                HStack(spacing: 5) {
                    Image(systemName: granted ? "checkmark.circle.fill" : "circle.dashed")
                    Text(status)
                }.font(.caption).foregroundStyle(granted ? Color.green : .secondary)
                Button(actionTitle, action: action).controlSize(.small)
                    .accessibilityLabel("\(title) settings")
            }.fixedSize()
        }.padding(.vertical, 5)
    }
}

struct IntegrationStatusRow: View {
    let title: String
    let symbol: String
    let tint: Color
    let value: String
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(tint).frame(width: 24)
            Text(title)
            Spacer()
            Text(value).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }.padding(.vertical, 3)
    }
}

struct MicrophoneIntegrationRow: View {
    @ObservedObject var monitor: MicrophoneMonitor
    var body: some View {
        IntegrationStatusRow(title: "Microphone", symbol: "mic", tint: .secondary, value: monitor.status)
    }
}

struct ConnectedDeviceRow: View {
    let device: BluetoothMonitor.ConnectedDevice
    var body: some View {
        HStack(spacing: 12) {
            Group {
                if device.symbol == "bluetooth" { BluetoothGlyph().frame(width: 24, height: 24) }
                else { Image(systemName: device.symbol).font(.system(size: 24)) }
            }.foregroundStyle(.primary).frame(width: 34)
            VStack(alignment: .leading, spacing: 5) {
                Text(device.name).lineLimit(1)
                if let battery = device.battery, battery.left != nil || battery.right != nil || battery.caseLevel != nil {
                    HStack(spacing: 12) {
                        batteryPart("L", level: battery.left)
                        batteryPart("R", level: battery.right)
                        batteryPart("Case", level: battery.caseLevel)
                    }.font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Connected").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let percent = device.battery?.percentage {
                HStack(spacing: 5) {
                    Image(systemName: percent <= 20 ? "battery.25percent" : percent <= 50 ? "battery.50percent" : percent <= 75 ? "battery.75percent" : "battery.100percent")
                    Text("\(percent)%").monospacedDigit()
                }.foregroundStyle(percent <= 20 ? Color.orange : .green)
            }
        }.padding(.vertical, 7)
    }
    @ViewBuilder private func batteryPart(_ label: String, level: Int?) -> some View {
        if let level { Text("\(label) \(level)%").monospacedDigit() }
    }
}

struct ClockIntegrationRow: View {
    @ObservedObject var monitor: ClockMonitor
    var body: some View {
        IntegrationStatusRow(title: "Clock", symbol: "timer", tint: .orange,
                             value: monitor.reading == nil && monitor.status == "Waiting for a Clock timer" ? "No active timer" : monitor.status)
    }
}

/// Shown only when the Raycast Keyboard Brightness extension is installed.
struct RaycastHelperRow: View {
    let status: RaycastHelperTrust.Status
    let trust: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "light.max").foregroundStyle(.yellow).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text("Raycast keyboard brightness")
                if status == .changed {
                    Text("The extension's helper changed since it was last used. Use it only if you updated the extension.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else if status == .unsafe {
                    Text("Not used: the helper is unsigned, modified, or writable by other users.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            switch status {
            case .changed: Button("Use New Helper", action: trust).controlSize(.small)
            case .trusted: Text("In use").foregroundStyle(.secondary)
            default: Text("Not used").foregroundStyle(.secondary)
            }
        }
    }
}
