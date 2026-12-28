import IslandCore
import SwiftUI

struct IntegrationsPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var settings: SettingsStore
    @ObservedObject private var bluetooth: BluetoothMonitor
    @ObservedObject private var focus: FocusMonitor
    private let permissions: [AppPermission]

    init(model: AppModel, permissions: [AppPermission]) {
        self.model = model; self.permissions = permissions; settings = model.settings; bluetooth = model.bluetooth; focus = model.focus
    }

    var body: some View {
        PartPage("Integrations") {
            PartPermissions("Permissions", permissions)
            PartCard("Connected devices", icons: !bluetooth.devices.isEmpty) {
                if bluetooth.devices.isEmpty {
                    Text(settings.preferences.paused ? "Dynamite is paused" : "No connected Bluetooth devices").foregroundStyle(.secondary).partSpot("devices")
                } else {
                    ForEach(bluetooth.devices) { device in
                        ConnectedDeviceRow(device: device).partSpot(device.id == bluetooth.devices.first?.id ? "devices" : "device/\(device.id)")
                    }
                }
            }
            PartCard("Current state") {
                WiFiRow(monitor: model.wireless).partSpot("state/wifi")
                InternetRow(monitor: model.internet).partSpot("state/internet")
                StateRow("Focus", focus.status == "Focus off" ? "Off" : focus.status == "Focus on" ? "On" : focus.status).partSpot("state/focus")
                ClockRow(monitor: model.clock).partSpot("state/clock")
                MicrophoneRow(monitor: model.microphone).partSpot("state/microphone")
                if model.raycastHelperStatus != .absent {
                    RaycastHelperRow(status: model.raycastHelperStatus) { model.refreshRaycastHelper(trust: true) }.partSpot("state/raycast")
                }
            }
            PartCard {
                PartLink(String(localized: "Recheck permissions and connections")) {
                    bluetooth.refreshDevices()
                    model.refreshConnections()
                }.partSpot("recheck")
            }
        }
        .onAppear { bluetooth.refreshDevices() }
    }
}

private struct StateRow: View {
    let title: LocalizedStringKey, value: String
    init(_ title: LocalizedStringKey, _ value: String) { self.title = title; self.value = value }
    var body: some View { LabeledContent { PartStatus(shown(value), kind) } label: { Text(title) } }
    /// From the English text of the monitors. What is neither good nor bad, such as a Focus that is off, gets the grey symbol.
    private var kind: PartStatus.Kind {
        if ["Connecting…", "Checking internet…"].contains(value) { return .busy }
        if value == "Offline" || value.hasPrefix("Needs") || value.contains("unavailable") { return .problem }
        if ["On", "Online", "Connected", "Default input unmuted"].contains(value) || ["Personal Hotspot connected", "Mirroring", "Following"].contains(where: value.hasPrefix) { return .good }
        return .off
    }
}
private struct WiFiRow: View {
    @ObservedObject var monitor: WirelessMonitor
    var body: some View { StateRow("Wi-Fi", monitor.status.replacingOccurrences(of: "Wi-Fi connected", with: "Connected")) }
}
private struct InternetRow: View {
    @ObservedObject var monitor: InternetMonitor
    var body: some View { StateRow("Internet", monitor.status) }
}
/// On its own: Clock publishes every second while a timer runs, and the rest of the page stays still.
private struct ClockRow: View {
    @ObservedObject var monitor: ClockMonitor
    var body: some View {
        StateRow("Clock", monitor.reading == nil && monitor.status == "Waiting for a Clock timer" ? "No active timer" : monitor.status)
    }
}
private struct MicrophoneRow: View {
    @ObservedObject var monitor: MicrophoneMonitor
    var body: some View { StateRow("Microphone", monitor.status) }
}

private struct ConnectedDeviceRow: View {
    let device: BluetoothMonitor.ConnectedDevice
    var body: some View {
        HStack(spacing: 12) {
            Group {
                if device.symbol == "bluetooth" { BluetoothGlyph().frame(width: 20, height: 20) }
                else { Image(systemName: device.symbol).font(.system(size: 18)) }
            }.frame(width: PartStyle.icon).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.name).lineLimit(1)
                if let battery = device.battery, battery.left != nil || battery.right != nil || battery.caseLevel != nil {
                    HStack(spacing: 12) {
                        part(String(localized: "L", comment: "Left earbud"), battery.left)
                        part(String(localized: "R", comment: "Right earbud"), battery.right)
                        part(String(localized: "Case"), battery.caseLevel)
                    }.font(.partSmall).foregroundStyle(.secondary)
                } else {
                    Text("Connected").font(.partSmall).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if let percent = device.battery?.percentage {
                HStack(spacing: 5) {
                    Image(systemName: percent <= 20 ? "battery.25percent" : percent <= 50 ? "battery.50percent" : percent <= 75 ? "battery.75percent" : "battery.100percent")
                    Text(verbatim: "\(percent)%").monospacedDigit()
                }.foregroundStyle(percent <= 20 ? Color.orange : .green)
            }
        }.padding(.vertical, 3)
    }
    @ViewBuilder private func part(_ label: String, _ level: Int?) -> some View {
        if let level { Text(verbatim: "\(label) \(level)%").monospacedDigit() }
    }
}

/// Shown only when the Raycast Keyboard Brightness extension is installed.
private struct RaycastHelperRow: View {
    let status: RaycastHelperTrust.Status
    let trust: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            PartRowText {
                Text("Raycast keyboard brightness")
                if status == .changed { Text("The extension’s helper changed since it was last used. Use it only if you updated the extension.") }
                if status == .unsafe { Text("Not used: the helper is unsigned, modified, or writable by other users.") }
            }
            Spacer(minLength: 0)
            switch status {
            case .changed: Button("Use New Helper", action: trust).controlSize(.small)
            case .trusted: PartStatus("In use", .good)
            case .unsafe: PartStatus("Not used", .problem)
            default: PartStatus("Not used", .off)
            }
        }
    }
}
