import IslandCore
import SwiftUI

struct GeneralPage: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var loginItem: LoginItemController
    let diagnostic: PerformanceDiagnostic
    let showWelcome: () -> Void

    var body: some View {
        PartPage("General") {
            PartCard("Startup and windows") {
                Toggle("Open at login", isOn: Binding(get: { loginItem.enabled }, set: { loginItem.setEnabled($0) })).partSpot("login")
                if let message = loginItem.message {
                    HStack(spacing: 12) {
                        Text(message).font(.partSmall).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Button("Open Login Items") { loginItem.openSettings() }
                    }
                }
                Toggle("Show in menu bar", isOn: $settings.preferences.showMenuBarIcon).partSpot("menubar")
                Toggle("Keep settings on top", isOn: $settings.preferences.keepSettingsOnTop).partSpot("ontop")
                PartLink(String(localized: "Show Welcome Again")) { showWelcome() }.partSpot("welcome")
            }
            PartCard("Display") {
                PartPicker("Show activities on", selection: $settings.preferences.placement) {
                    ForEach(DisplayPlacement.allCases, id: \.self) { Text($0.title).tag($0) }
                }.partSpot("display")
            }
            PartCard("Presentation") {
                Toggle("Pause all activities", isOn: $settings.preferences.paused).partSpot("pause")
            }
            PartCard("Performance test", note: "Records CPU, memory and occasional stack samples for 12 hours. Files stay on this Mac.") {
                PerformanceTestRow(diagnostic: diagnostic).partSpot("performance")
            }
        }
    }
}

private struct PerformanceTestRow: View {
    @ObservedObject var diagnostic: PerformanceDiagnostic
    var body: some View {
        HStack(spacing: 8) {
            Text(shown(diagnostic.status)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Show files") { diagnostic.showFiles() }.disabled(diagnostic.folder == nil)
            if diagnostic.active { Button("Stop test") { diagnostic.stop() } }
            else { Button("Start 12-hour test") { diagnostic.start() } }
        }
    }
}
