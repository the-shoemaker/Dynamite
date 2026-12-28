import IslandCore
import SwiftUI

/// The pages of the settings, inside the window and sidebar all the apps share (Parts).
struct SettingsPages: View {
    let model: AppModel
    let nav: PartNav
    let permissions: [AppPermission]
    let showWelcome: () -> Void
    @StateObject private var activities = ActivitiesState()

    private static let groups: [[PartTab]] = [
        [PartTab("general", "General", "gearshape")],
        [PartTab("activities", "Activities", "waveform.path"), PartTab("shortcuts", "Shortcuts", "command"),
         PartTab("integrations", "Integrations", "square.stack.3d.up")]
    ]

    var body: some View {
        PartSettings(nav: nav, groups: Self.groups) { id in
            switch id {
            case "activities": ActivitiesPage(state: activities, model: model, settings: model.settings, mediaKeys: model.mediaKeys, nav: nav)
            case "shortcuts": ShortcutsPage(settings: model.settings, hotKeys: model.hotKeys, availableFeatures: model.availableFeatures)
            case "integrations": IntegrationsPage(model: model, permissions: permissions)
            case _ where PartAbout.pages.contains(id): AboutPage(updater: model.updater, page: id)
            default: GeneralPage(settings: model.settings, diagnostic: model.diagnostic, showWelcome: showWelcome)
            }
        }
    }
}

extension AppModel {
    var availableFeatures: [Feature] { ActivitySettingsGroup.available(hasInternalBattery: hasInternalBattery).flatMap(\.features) }
}

/// What a monitor says about itself, in the language of the app. The monitors keep the English text, which the code can compare.
func shown(_ status: String) -> String {
    status.components(separatedBy: " · ").map { Bundle.main.localizedString(forKey: $0, value: $0, table: nil) }.joined(separator: " · ")
}
