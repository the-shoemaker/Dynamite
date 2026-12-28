import ApplicationServices
import IslandCore
import SwiftUI

// Property-wrapper spelling avoids the newer SDK's optional State macro plugin.
private typealias ViewState<Value> = SwiftUI.State<Value>

struct IntegrationsPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var settings: SettingsStore
    @ObservedObject private var bluetooth: BluetoothMonitor
    @ObservedObject private var focus: FocusMonitor
    @ObservedObject private var airDrop: AirDropMonitor
    @ViewState<Bool> private var accessibilityAllowed = AXIsProcessTrusted()

    init(model: AppModel) {
        self.model = model; settings = model.settings; bluetooth = model.bluetooth; focus = model.focus; airDrop = model.airDrop
    }

    var body: some View {
        PartPage("Integrations") {
            PartCard("Permissions") {
                PermissionRow("Accessibility", "Volume and brightness keys, Caps Lock, and timer controls.", accessibilityAllowed ? .allowed : .needed) {
                    if accessibilityAllowed { SystemPrivacy.open("Privacy_Accessibility") } else { model.mediaKeys.requestAccess() }
                }.partSpot("accessibility")
                PermissionRow("Full Disk Access", "For Focus changes. macOS grants broader file access.", focusAccess) { SystemPrivacy.open("Privacy_AllFiles") }.partSpot("fulldisk")
                PermissionRow("Downloads folder", "For received AirDrop files and their Open actions.", downloadsAccess) { SystemPrivacy.open("Privacy_FilesAndFolders") }.partSpot("downloads")
            }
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
                    accessibilityAllowed = AXIsProcessTrusted()
                    bluetooth.refreshDevices()
                    model.refreshConnections()
                }.partSpot("recheck")
            }
        }
        .onAppear { accessibilityAllowed = AXIsProcessTrusted(); bluetooth.refreshDevices() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            accessibilityAllowed = AXIsProcessTrusted()
        }
    }
    private var focusAccess: PermissionRow.State {
        if focus.status == "Focus on" || focus.status == "Focus off" { return .allowed }
        return focus.status == "Needs Full Disk Access" ? .needed : .unknown
    }
    private var downloadsAccess: PermissionRow.State {
        if airDrop.status == "Watching AirDrop receipts" || airDrop.status == "AirDrop received" { return .allowed }
        return airDrop.status.contains("Allow Downloads") ? .needed : .unknown
    }
}

private struct PermissionRow: View {
    enum State { case allowed, needed, unknown }
    let title: LocalizedStringKey, detail: LocalizedStringKey, state: State, action: () -> Void
    init(_ title: LocalizedStringKey, _ detail: LocalizedStringKey, _ state: State, action: @escaping () -> Void) {
        self.title = title; self.detail = detail; self.state = state; self.action = action
    }
    var body: some View {
        HStack(spacing: 12) {
            PartRowText { Text(title); Text(detail) }
            Spacer(minLength: 0)
            HStack(spacing: 5) {
                Image(systemName: state == .allowed ? "checkmark.circle.fill" : "circle.dashed")
                Text(state == .allowed ? "Allowed" : state == .needed ? "Needs access" : "Not checked")
            }.font(.partSmall).foregroundStyle(state == .allowed ? Color.green : .secondary).fixedSize()
            Button("Open…", action: action).controlSize(.small).fixedSize().accessibilityLabel(Text(title))
        }.padding(.vertical, 3)
    }
}

private struct StateRow: View {
    let title: LocalizedStringKey, value: String
    init(_ title: LocalizedStringKey, _ value: String) { self.title = title; self.value = value }
    var body: some View { LabeledContent { Text(shown(value)) } label: { Text(title) } }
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
            case .trusted: Text("In use").foregroundStyle(.secondary)
            default: Text("Not used").foregroundStyle(.secondary)
            }
        }
    }
}
