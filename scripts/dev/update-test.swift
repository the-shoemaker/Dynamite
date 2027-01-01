import AppKit
import Sparkle
final class Driver: NSObject, SPUUserDriver {
    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) { reply(.init(automaticUpdateChecks: false, sendSystemProfile: false)) }
    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) { print("checking") }
    func showUpdateFound(with item: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) { print("found", item.displayVersionString, item.versionString, "notes:", (item.itemDescription ?? "").prefix(90)); reply(.install) }
    func showUpdateReleaseNotes(with data: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: any Error) {}
    func showUpdateNotFoundWithError(_ error: any Error, acknowledgement: @escaping () -> Void) { print("not found", error); acknowledgement(); exit(2) }
    func showUpdaterError(_ error: any Error, acknowledgement: @escaping () -> Void) { print("ERROR", error); acknowledgement(); exit(3) }
    func showDownloadInitiated(cancellation: @escaping () -> Void) { print("downloading") }
    func showDownloadDidReceiveExpectedContentLength(_ n: UInt64) { print("size", n) }
    func showDownloadDidReceiveData(ofLength length: UInt64) {}
    func showDownloadDidStartExtractingUpdate() { print("extracting") }
    func showExtractionReceivedProgress(_ progress: Double) {}
    // Dismiss: installs once the app isn't running, without starting it.
    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) { print("verified, ready"); reply(.dismiss); DispatchQueue.main.asyncAfter(deadline: .now() + 20) { exit(0) } }
    func showInstallingUpdate(withApplicationTerminated t: Bool, retryTerminatingApplication: @escaping () -> Void) { print("installing") }
    func showUpdateInstalledAndRelaunched(_ r: Bool, acknowledgement: @escaping () -> Void) { print("installed"); acknowledgement() }
    func showUpdateInFocus() {}
    func dismissUpdateInstallation() { print("done") }
}
setbuf(stdout, nil)
let host = Bundle(path: CommandLine.arguments[1])!
let updater = SPUUpdater(hostBundle: host, applicationBundle: host, userDriver: Driver(), delegate: nil)
try updater.start(); updater.checkForUpdates()
DispatchQueue.main.asyncAfter(deadline: .now() + 90) { print("timeout"); exit(4) }
NSApplication.shared.setActivationPolicy(.prohibited); NSApplication.shared.run()
