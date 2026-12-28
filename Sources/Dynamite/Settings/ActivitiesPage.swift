import ApplicationServices
import IslandCore
import SwiftUI

// Property-wrapper spelling avoids the newer SDK's optional State macro plugin.
private typealias ViewState<Value> = SwiftUI.State<Value>

/// What is unfolded and previewed. Outlives the page, so it is still there after a look at another one.
@MainActor
final class ActivitiesState: ObservableObject {
    @Published var preview = Feature.volume
    @Published var previewsNotch = true
    @Published var open: Feature?
    @Published var closedGroups: Set<String> = []
    private var lastAim = 0

    /// Unfolds what a search result is in. The page scrolls there right after.
    func reveal(_ aim: PartNav.Aim?, in groups: [ActivitySettingsGroup]) {
        guard let aim, aim.turn != lastAim else { return }
        lastAim = aim.turn
        let parts = aim.spot.split(separator: "/")
        guard parts.first == "activity", parts.count > 1, let feature = Feature(rawValue: String(parts[1])) else { return }
        if let group = groups.first(where: { $0.features.contains(feature) }) { closedGroups.remove(group.id) }
        preview = feature
        open = feature
    }
}

struct ActivitiesPage: View {
    @ObservedObject var state: ActivitiesState
    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var mediaKeys: MediaKeyMonitor
    let nav: PartNav
    @ViewState<Bool> private var accessibilityAllowed = AXIsProcessTrusted()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var groups: [ActivitySettingsGroup] { ActivitySettingsGroup.available(hasInternalBattery: model.hasInternalBattery) }
    private var motion: Animation? { reduceMotion ? nil : .snappy(duration: 0.2) }

    var body: some View {
        PartPage("Activities") {
            PartCard("Preview") { preview.partSpot("preview") }
            if !accessibilityAllowed && !settings.preferences.paused {
                PartCard {
                    HStack(spacing: 8) {
                        PartRowText {
                            Text("Allow keyboard replacement")
                            Text("Accessibility is needed for volume, brightness, and global Caps Lock updates.")
                        }
                        Spacer(minLength: 4)
                        Button("Check again") { accessibilityAllowed = AXIsProcessTrusted(); model.refreshConnections() }
                        Button("Allow…") { mediaKeys.requestAccess() }
                    }
                }
            }
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 8) {
                    header(group)
                    if !state.closedGroups.contains(group.id) {
                        PartCard(icons: true) {
                            ForEach(group.features) { ActivityRow(feature: $0, state: state, model: model, settings: settings) }
                        }
                    }
                }
            }
            HStack {
                Text(settings.preferences.paused ? "Activities are paused." : mediaKeys.active ? "Keyboard replacement is active." : "Keyboard replacement is inactive.")
                    .font(.partSmall).foregroundStyle(.secondary)
                Spacer()
                if settings.preferences.paused { Button("Resume") { settings.preferences.paused = false } }
            }
            .padding(.horizontal, PartStyle.inset)
        }
        .onAppear { accessibilityAllowed = AXIsProcessTrusted() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            accessibilityAllowed = AXIsProcessTrusted()
        }
        .onReceive(nav.$aim) { state.reveal($0, in: groups) }
    }

    /// The title of a card, which also folds it.
    private func header(_ group: ActivitySettingsGroup) -> some View {
        let isClosed = state.closedGroups.contains(group.id)
        return Button {
            withAnimation(motion) {
                if isClosed { state.closedGroups.remove(group.id) } else { state.closedGroups.insert(group.id) }
            }
        } label: {
            HStack(spacing: 6) {
                Text(group.title).font(.headline)
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isClosed ? 0 : 90))
                Spacer(minLength: 0)
            }.padding(.horizontal, PartStyle.inset).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(group.title).accessibilityAddTraits(.isHeader)
        .accessibilityValue(isClosed ? "Collapsed" : "Expanded")
    }

    private var preview: some View {
        VStack(spacing: 12) {
            DisplayPreviewScene(activity: .preview(state.preview, preferences: settings.preferences),
                                notched: state.previewsNotch, blackBackground: blackBackground)
            HStack {
                Picker("Activity", selection: $state.preview) {
                    ForEach(model.availableFeatures) { Text($0.title).tag($0) }
                }.labelsHidden().fixedSize()
                Spacer(minLength: 8)
                Button("Show on screen", systemImage: "play") { model.preview(state.preview, notch: state.previewsNotch) }.labelStyle(.titleAndIcon)
            }
            ViewThatFits(in: .horizontal) {
                HStack { displays; Spacer(minLength: 8); backgrounds }
                VStack(alignment: .leading) { displays; backgrounds }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.vertical, 7)
    }
    @AppStorage("preview.blackBackground") private var blackBackground = false
    private var displays: some View {
        SteadySegments(labels: [String(localized: "MacBook"), String(localized: "External display")], name: String(localized: "Preview display"),
                       selection: Binding(get: { state.previewsNotch ? 0 : 1 }, set: { state.previewsNotch = $0 == 0 }))
            .fixedSize().transaction { $0.animation = nil }
    }
    private var backgrounds: some View {
        SteadySegments(labels: [String(localized: "macOS style"), String(localized: "Dark")], name: String(localized: "Preview background"),
                       selection: Binding(get: { blackBackground ? 1 : 0 }, set: { blackBackground = $0 == 1 }))
            .fixedSize().transaction { $0.animation = nil }
    }
}

/// One activity: its switch, and unfolded everything that can be set about it.
private struct ActivityRow: View {
    let feature: Feature
    @ObservedObject var state: ActivitiesState
    let model: AppModel
    @ObservedObject var settings: SettingsStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var preference: FeaturePreference { settings.preferences.preference(for: feature) }
    private var isOpen: Bool { state.open == feature }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            line.partSpot(SettingsEntries.spot(feature))
            if isOpen { details.padding(.leading, PartStyle.icon + 12).padding(.top, 12).padding(.bottom, 7) }
        }
    }

    private var line: some View {
        HStack(spacing: 12) {
            Group {
                if feature == .airDrop { AirDropGlyph().frame(width: 18, height: 18) }
                else if feature == .bluetooth { BluetoothGlyph().frame(width: 18, height: 18) }
                else { Image(systemName: feature.symbol).font(.system(size: 15)) }
            }
            .foregroundStyle(feature.tint == .white ? Color.primary : feature.tint)
            .frame(width: PartStyle.icon).accessibilityHidden(true)
            Button {
                state.preview = feature
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { state.open = isOpen ? nil : feature }
            } label: {
                HStack(spacing: 5) {
                    Text(feature.title)
                    Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold))
                        .rotationEffect(.degrees(isOpen ? 90 : 0)).foregroundStyle(.tertiary)
                    Spacer(minLength: 0)
                }.frame(minHeight: 28).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("\(feature.title) settings").accessibilityValue(isOpen ? "Expanded" : "Collapsed")
            Text(summary).font(.partSmall).monospacedDigit().foregroundStyle(.secondary)
            Button { state.preview = feature; model.preview(feature, notch: state.previewsNotch) } label: {
                Image(systemName: "play").font(.system(size: 11)).frame(width: 20, height: 20).contentShape(Rectangle())
            }.buttonStyle(.borderless).help("Preview \(feature.title)").accessibilityLabel("Preview \(feature.title)")
            Toggle(feature.title, isOn: Binding(get: { preference.enabled }, set: { settings.setEnabled(feature, $0) }))
                .toggleStyle(.switch).labelsHidden().controlSize(.small)
        }
    }
    private var summary: String {
        if feature == .internetOffline && settings.preferences.keepOfflineVisible { return preference.enabled ? String(localized: "Always") : String(localized: "Off") }
        if [.capsLock, .clockTimer, .airDrop].contains(feature) { return preference.enabled ? String(localized: "On") : String(localized: "Off") }
        return ActivityDuration.label(preference.duration, compact: true)
    }

    private func spot(_ setting: String) -> String { SettingsEntries.spot(feature, setting) }

    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            if feature.supportsProgressBar {
                Toggle("Show progress bar", isOn: Binding(get: { preference.showProgressBar == true }, set: { settings.setProgressBar(feature, $0) }))
                    .partSpot(spot("bar"))
            }
            if feature == .airPods {
                Toggle("Show case battery", isOn: $settings.preferences.showAirPodsCaseBattery).partSpot(spot("case"))
            }
            if feature == .dateTime { schedule }
            if feature == .internetOffline {
                Toggle("Keep visible while offline", isOn: $settings.preferences.keepOfflineVisible).partSpot(spot("keep"))
            }
            if feature != .airDrop {
                PartSlider(SettingsEntries.durationTitle(feature),
                           value: Binding(get: { ActivityDuration.index(for: preference.duration) }, set: { settings.setDuration(feature, ActivityDuration.seconds(at: $0)) }),
                           in: 0...Double(ActivityDuration.steps.count - 1), step: 1) { ActivityDuration.label(ActivityDuration.seconds(at: $0)) }
                    .disabled(feature == .internetOffline && settings.preferences.keepOfflineVisible)
                    .partSpot(spot("duration"))
                if preference.duration != feature.defaultDuration {
                    Button("Reset duration") { settings.setDuration(feature, feature.defaultDuration) }.controlSize(.small)
                }
            }
            if feature == .microphoneMute { MicrophoneStatus(monitor: model.microphone) }
            if feature == .brightness {
                Toggle("Smooth brightness", isOn: $settings.preferences.smoothBrightness).partSpot(spot("smooth"))
                Toggle("Show Vivid extra-range indicator", isOn: $settings.preferences.vividCompatibility).partSpot(spot("vivid"))
                Button("Hide Vivid’s center indicator") { _ = VividBridge.hideIndicator() }.controlSize(.small).partSpot(spot("vividhide"))
            }
            if [.internetOffline, .internetOnline].contains(feature) { InternetProbeAddressRow(settings: settings).partSpot(spot("ping")) }
            if feature == .focus {
                Button("Open Full Disk Access settings") { SystemPrivacy.open("Privacy_AllFiles") }.controlSize(.small)
            }
            if let threshold {
                PartSlider("Notify at", value: threshold, in: feature == .chargeTarget ? 50...100 : 5...40, step: 5) { "\(Int($0))%" }
                    .partSpot(spot("threshold"))
            }
            if feature == .chargeTarget {
                Toggle("Fill battery bars at target", isOn: $settings.preferences.fillBatteryBarToTarget)
                    .disabled(settings.preferences.chargeTarget == 100).partSpot(spot("fill"))
            }
            if let hint { Text(hint).font(.partSmall).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var schedule: some View {
        PartPicker("Show automatically", selection: $settings.preferences.dateTimeSchedule) {
            ForEach(DateTimeSchedule.allCases) { Text($0.title).tag($0) }
        }
        .disabled(!preference.enabled).partSpot(spot("schedule"))
        if settings.preferences.dateTimeSchedule == .interval {
            HStack(spacing: 6) {
                Text("Minutes between alerts").accessibilityHidden(true)
                Spacer(minLength: 0)
                TextField("Minutes between alerts", value: Binding(get: { settings.preferences.dateTimeIntervalMinutes }, set: {
                    settings.preferences.dateTimeIntervalMinutes = min(1440, max(1, $0))
                }), format: .number.grouping(.never)).labelsHidden().textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: 55)
                Stepper("Minutes between alerts", value: $settings.preferences.dateTimeIntervalMinutes, in: 1...1440).labelsHidden()
            }
            .disabled(!preference.enabled)
        }
    }

    private var threshold: Binding<Double>? {
        let path: WritableKeyPath<Preferences, Int>
        switch feature {
        case .chargeTarget: path = \.chargeTarget
        case .lowBattery: path = \.lowThreshold
        case .airPodsLowBattery: path = \.airPodsLowThreshold
        case .airPodsCaseLowBattery: path = \.airPodsCaseLowThreshold
        default: return nil
        }
        return Binding(get: { Double(settings.preferences[keyPath: path]) }, set: { settings.preferences[keyPath: path] = Int($0) })
    }

    private var hint: LocalizedStringKey? {
        let showsAirPods = settings.preferences.preference(for: .airPods).enabled
        switch feature {
        case .clockTimer: return "Hover for controls; click the time to open Clock."
        case .airDrop: return "Shows files received in Downloads."
        case .airPods: return "Shows the lower earbud battery level. With a low-battery warning on, levels at or below it are red."
        case .airPodsLowBattery: return showsAirPods ? "Warns once when the earbuds drop to this level while connected." : "Requires AirPods battery."
        case .airPodsCaseLowBattery: return showsAirPods ?
            "Warns once when the case drops to this level. macOS updates the case level only when it is open or the AirPods are in it." : "Requires AirPods battery."
        case .chargeTarget: return settings.preferences.chargeTarget == 100 ? nil :
            "Filling at target makes battery bars full at \(String(settings.preferences.chargeTarget))%. The percentage stays exact; low battery always shows the real level."
        case .microphoneMute: return "Tracks the Mac’s microphone; app mute buttons may differ."
        case .brightness: return "Brightness keys control the normal range."
        case .focus: return "Requires Full Disk Access."
        default: return nil
        }
    }
}

enum SystemPrivacy {
    static func open(_ pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }
}

private struct MicrophoneStatus: View {
    @ObservedObject var monitor: MicrophoneMonitor
    var body: some View { Text(shown(monitor.status)).font(.partSmall).foregroundStyle(.secondary) }
}

private struct InternetProbeAddressRow: View {
    @ObservedObject var settings: SettingsStore
    @ViewState<String> private var draft = ""
    private var normalized: String? { InternetProbeSettings.normalizedAddress(draft) }
    private var usual: String { InternetProbeSettings.defaultAddress }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Ping target").fixedSize().accessibilityHidden(true)
                Spacer(minLength: 0)
                TextField("IPv4 address", text: $draft).textFieldStyle(.roundedBorder).frame(maxWidth: 130)
                    .accessibilityLabel("Internet ping target IPv4 address").onSubmit(apply)
                Button("Apply", action: apply).fixedSize().disabled(normalized == nil || normalized == settings.preferences.internetProbeAddress)
                Button { draft = usual; settings.preferences.internetProbeAddress = usual } label: { Image(systemName: "arrow.counterclockwise") }
                    .help("Reset to \(usual)").accessibilityLabel("Reset to \(usual)").disabled(draft == usual && settings.preferences.internetProbeAddress == usual)
            }
            if normalized == nil && !draft.isEmpty {
                Text("Enter a valid IPv4 address, such as 9.9.9.9.").font(.partSmall).foregroundStyle(.red)
            }
        }
        .onAppear { draft = settings.preferences.internetProbeAddress }
        .onChange(of: settings.preferences.internetProbeAddress) { _, value in draft = value }
    }
    private func apply() {
        guard let normalized else { return }
        draft = normalized
        settings.preferences.internetProbeAddress = normalized
    }
}

/// AppKit owns the segment layout. Changing any SwiftUI slider cannot redistribute
/// the labels or interpolate segment widths through an inherited transaction.
private struct SteadySegments: NSViewRepresentable {
    let labels: [String], name: String
    @Binding var selection: Int
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl(labels: labels, trackingMode: .selectOne, target: context.coordinator, action: #selector(Coordinator.select(_:)))
        control.controlSize = .small
        control.segmentStyle = .rounded
        control.setAccessibilityLabel(name)
        return control
    }
    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.parent = self
        control.selectedSegment = selection
    }
    final class Coordinator: NSObject {
        var parent: SteadySegments
        init(_ parent: SteadySegments) { self.parent = parent }
        @MainActor @objc func select(_ control: NSSegmentedControl) { parent.selection = control.selectedSegment }
    }
}
