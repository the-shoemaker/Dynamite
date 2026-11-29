# macOS 27.2 native popup regression

Tested on macOS 27.2, build 26B123, on November 1, 2026. Native AirPods connection and stem-volume suppression remains unresolved. During the follow-up combined test, the user confirmed both native popups still appeared. An earlier wrong-device connection made some initial tests inconclusive. No public release was made. The local build is version 1.0.2, build 11.

## Captured behavior

- MenuBarAgent still publishes `smart-routing-system-banner` and `volume-system-banner`. The host and identifiers have not changed.
- The dedicated windows expose `AXRaise`; neither exposes a dismiss action. Position is writable, while size and minimization are not.
- Position writes report success, but the same AX window repeatedly returns to its original onscreen position. In the first bounded trace, 72 of 95 recorded volume readbacks and 23 of 41 connection readbacks were already onscreen. These are truncated diagnostic captures, not full-session totals.
- Six alternative offscreen coordinates were each followed by a reset. Trying more writes does not establish suppression.
- Optional WindowServer transform and opacity calls also reported success, but the requested changed values did not persist in readback. The user confirmed native popups still appeared. Those experiments were removed from the app.

The captures contain only popup identifiers, roles, positioning results, counters, and window metadata. Notification text was not recorded. The temporary logging switch and logging code were removed after testing. No network, notification, or Bluetooth preferences were changed.

## Changes retained

- `NativeBannerPositioner` allows at most four positioning writes for a window lifetime, including denied writes and successful writes that macOS immediately resets. Once an onscreen window exhausts that budget, further positioning requests do no AX reads or writes. A successful fourth hide still verifies as hidden.
- Restoration writes only occur for windows still observed offscreen. A window already restored by macOS is left in place.
- Destroyed windows are forgotten without a position write. Retained state is limited to 20 windows, and disable/shutdown restores and clears owned state.
- Queued notifications from a detached AX observer cannot operate after a new observer has attached.
- Exhausted onscreen windows lose their per-window movement/layout observations. Their exhausted budgets remain until destruction; broader layout events cannot reset those budgets or re-read their content.
- Output monitoring retries a newly selected but unready audio route four times, over 3.4 seconds. A Bluetooth output can publish its volume controls after its default-device notification, without changing device ID. The previous ID-only deduplication left monitoring unavailable in that case. Route changes and shutdown cancel the pending retry. A successful volume key can also recover observation after the retry period ends.
- The display picker is labeled "Show activities on".

The standalone native-banner verification runs the production positioner against the observed accept-then-reset behavior, denied writes, 100,000 repeated requests, successful relocations, unavailable readbacks, destruction, restoration, and state limits. These checks prove the retry bounds; they do not prove native popup suppression on 27.2.

The full verification suite passed outside the sandbox, including 99 Swift tests, six updater-configuration tests, and all lifecycle harnesses. The sandboxed filesystem harness could not start its observer; the same harness passed with native filesystem access. The final source contains no experimental transform/opacity calls or temporary banner logging.

## Current open-source comparison

On November 1, fetched production source text from the eight repositories below at immutable commits, searched for native suppression and Bluetooth paths, and followed the relevant call chains. This was source inspection, not a runtime test of those apps. No third-party code was executed or copied into Dynamite.

| Project / inspected commit | Mechanism in the source | Relevance to this regression |
| --- | --- | --- |
| [boringNotch, October 31](https://github.com/TheBoredTeam/boring.notch/blob/b7611bbf32c627a3427408fc142486900d71a23f/boringNotch/observers/MediaKeyInterceptor.swift) | A HID event tap handles volume/brightness keys and returns nil for intercepted events. | Prevents keyboard-triggered native HUDs. Does not establish suppression of device-originated AirPods swipes or Smart Routing banners. |
| [MewNotch, October 28](https://github.com/monuk7735/mew-notch/blob/666a16dec568f17047972d17b4aee19cea0112fe/MewNotch/Utils/Managers/MediaKeyManager.swift) | Consumes handled system-defined media-key events and applies hardware changes itself. | Same keyboard technique already used by Dynamite. |
| [volumeHUD, October 2](https://github.com/dannystewart/volumeHUD/blob/ceb8939997cc93ed0c917254f4cf3d147088b966/volumeHUD/MediaKeyInterceptor.swift) | Intercepts media keys. Its [volume observer](https://github.com/dannystewart/volumeHUD/blob/ceb8939997cc93ed0c917254f4cf3d147088b966/volumeHUD/VolumeMonitor.swift) uses key evidence and step heuristics for its own HUD. | Its HUD replacement claim does not demonstrate blocking these Bluetooth-originated native windows. |
| [BetterOSD, October 2](https://github.com/zmlabs/better-osd/blob/de3e24ddd3a58d6e8a2d70083ec3d080b47d16bb/BetterOSD/Services/MediaKeyMonitor.swift) | Routes and consumes system-defined media keys, with hardware controllers and native fallback. | Keyboard replacement; no MenuBarAgent banner suppression found in the reviewed production source. |
| [Atoll default dev branch, November 1](https://github.com/Ebullioscopic/Atoll/blob/70c1d0825d3ed22c2d5f48feacb8d34e2a1937be/DynamicIsland/managers/SystemOSDManager.swift) | Suspends `OSDUIHelper`, watches for replacement PIDs, and backs off from 150 ms to one second. Handles lock/sleep/wake transitions and restores the helper when relinquishing replacement or quitting. Also intercepts media keys. | Targets a different host from the two captured MenuBarAgent windows. This code is from dev, not a claim about its released behavior on 27.2. |
| [SlimHUD](https://github.com/AlexPerathoner/SlimHUD/blob/48a5ae387497c40722b997b994d7aec55b7832c5/SlimHUD/Services/OSDUIManager.swift) | Kickstarts and SIGSTOPs `OSDUIHelper`; restoration kills it so macOS can recreate it. | Legacy host suppression, not a demonstrated fix for our captured host. |
| [Glint](https://github.com/Roots26Hz/Glint/blob/7c26b886f394834878bbd8fdd5778ce4ed227982/Glint/Display/MediaKeyInterceptor.swift) | Consumes media keys when HUD replacement is enabled. Its [Bluetooth monitor](https://github.com/Roots26Hz/Glint/blob/7c26b886f394834878bbd8fdd5778ce4ed227982/Glint/Bluetooth/BluetoothMonitor.swift) emits its own device banners. | Detection and drawing a Bluetooth banner do not prove native connection-banner suppression. |
| [ghnotch](https://github.com/aymandakirgh/ghnotch/blob/8d91edaebe75308e3575a3306b587990efcb9e45/docs/PARITY-ROADMAP.md) | Its roadmap chooses media-key interception and explicitly rejects OSDUIHelper suspension. | A plan, not evidence of an implemented 27.2 AirPods workaround. |

No reviewed production source supplied an implementation for hiding these exact MenuBarAgent banners. That is a finding about these repositories and commits, not proof that no solution exists. Their generic "system HUD replacement" wording must not be treated as a successful AirPods swipe/connection test on macOS 27.2.

## Closed-source apps and developer reports

Follow-up research on November 1 covered official support pages, release notes, public issue reports, developer discussions, and blog posts. These are documented claims and reports, not runtime tests of the other apps.

- **AirBuddy provides the strongest directly relevant admission.** Its [Action HUD documentation](https://support.airbuddy.app/articles/how-to-use-the-action-hud/) says macOS 26.3 and later prevents it from hiding corresponding system volume/brightness indicators, so its own events are disabled by default. Its [AirPods volume FAQ](https://support.airbuddy.app/articles/if-you-see-airbuddy-volume-indicator-for-airpods-in-macos-sonoma/) explicitly warns that enabling the volume event can produce both indicators. Its [beta release history](https://releasenotes.airbuddy.app/Beta/) records the removal of hiding support in the February 20, 2026 beta, after an earlier Tahoe-specific implementation. This supports an OS compatibility problem beyond Dynamite; it does not prove suppression is impossible.
- **Alcove has historical duplicate-HUD reports.** [Issue 562](https://github.com/henrikruscon/alcove-releases/issues/562) describes native volume/brightness returning after a macOS 26.3 beta update with Alcove 1.5.0. [Issue 587](https://github.com/henrikruscon/alcove-releases/issues/587) reports the same behavior with 1.5.1 and was closed as a duplicate. The release repository was archived in June. These reports do not establish the behavior of current Alcove on 27.2 or specifically test AirPods swipes.
- **The old global banner preference is not a verified 27 workaround.** In [MonitorControl discussion 1873](https://github.com/MonitorControl/MonitorControl/discussions/1873), asentientbot suggested `EnableSystemBanners=false` in May, then reported it broken on macOS 27 in June and again in August. Later comments about restoring traditional OSD or invoking Control Center UI concern drawing feedback, not preventing AirPods-originated banners. The preference was not applied.
- **BetterDisplay documents the remaining distinction.** Its [OSD FAQ](https://betterdisplay.pro/guide/faq/general/osd-style/) says it displays keyboard feedback for adjustments it handles and macOS can still display its own OSD for independently handled adjustments. [Issue 5619](https://github.com/waydabber/BetterDisplay/issues/5619) concerns invoking system OSD, not hiding it. Neither supplies an AirPods suppression method.
- **MediaMate remains an unverified comparison candidate.** Its [release notes](https://github.com/Wouter01/MediaMate-Releases/releases) advertise macOS 27 support and earlier macOS 26 native-HUD/flicker fixes. No reviewed report or release note confirms hiding AirPods stem-volume or Smart Routing banners on 27.2, and no implementation is disclosed. General OS support cannot be counted as a successful test of this path.
- **Generic product claims do not settle this issue.** [Notchy's FAQ](https://notchy.dev/faqs/) describes handling hardware volume/brightness keys. [DynamicLake's DynaKeys post](https://www.dynamiclake.com/blog/dynakeys-effortless-volume-brightness-and-keyboard-light-control), dated March 2025, describes custom controls and visuals. Neither documents a working 27.2 device-originated suppression mechanism. Newer notification-banner relocation claims found in other apps concern Notification Center banners, a different host and lifecycle from these MenuBarAgent system windows.

The follow-up found more evidence of compatibility limitations, but no verified replacement technique for the two captured native windows. No OS preferences were changed and no third-party app or downloaded code was executed for this research.

## Further local experiments

The official MediaMate `v3.8.4_321` ZIP was downloaded into `/tmp` for static inspection, without installing or running MediaMate. The extracted main executable's SHA-256 is `891e084c0ed5e883e033370668414e3690f37f4996cf7dd9c05f5b540b8d5488`. Its native-HUD handling registers `com.apple.GameOverlayUI.dashboardControlsVisibilityChanged`, sets that notification's state to one, and restores zero on cleanup. Its callback reasserts one when the state becomes zero. This is a concrete mechanism in that binary, not evidence that it works on 27.2.

The installed 27.2 ControlCenter binary instead registers `com.apple.private.restrict-post.GameOverlayUI.dashboardControlsVisibilityChanged`. A small local native probe checked both names with immediate restoration and no notification posting:

| State probe | Registration/read result | Write result | Immediate readback | Restored state |
| --- | --- | --- | --- | --- |
| Legacy name | 0 / 0 | 0 | 1 | 0 |
| Protected name used by 27.2 | 0 / 0 | 0 | 0 | 0 |

Both started at zero. The legacy state accepted the change, while the state used by ControlCenter did not retain it despite reporting success. The experiment left both at zero. No preferences were written, no services were restarted, and no system entitlements or security settings were altered. Separately, ControlCenter's system-banner XPC connection code checks `com.apple.private.system-banner-client`; inspecting the MenuBarClient protocol revealed no general third-party dismiss-foreign-banner operation.

A temporary, opt-in app probe then tried direct dismissal on an exact, passive Smart Routing connection banner. `AXCancel` returned `-25206` (`actionUnsupported`), `AXDismiss` and `AXClose` returned `-25205` (`attributeUnsupported`), and `AXCloseButton`, `AXCancelButton`, and `AXProxy` had no value (`-25212`). The user reported that both connection and volume popups remained visible. The volume probe did not capture a window in that first combined test, so this is direct-action evidence for the connection banner only.

The initial input trace captured keyboard volume events, but reached its event-count cap before the end of testing. It cannot establish whether AirPods swipes generated CGEvents. A follow-up probe deduplicates other event subtypes so they cannot consume the media-event budget, and records volume-watcher configuration without notification text. These temporary probes are removed from production source after testing.

The output lifecycle harness now covers delayed control readiness with an unchanged device ID, 2,000 duplicate route callbacks while unready, retry exhaustion, recovery through a successful key, and cancellation on shutdown. These checks reproduce and verify the monitoring bug independently of native popup suppression.

The full follow-up suite passed: 99 Swift tests, six updater tests, and all lifecycle harnesses. A final output-only rerun also passed after adding a guard and regression case for a route change during key-based recovery. The installed clean app is 1.0.2 build 11, with temporary probes removed. The saved `preferences.v1` hash remained unchanged. The Mac locked before the final live swipe check and normal app reload could be completed; the test process may remain until the next normal quit/relaunch, with its opt-in probe limited to a ten-minute deadline and its startup switch removed. Suppression must not be represented as fixed or released.

On November 5, after the user unlocked the Mac, the existing instance quit normally and the clean app launched from `/Applications/Dynamite.app`. Activity Monitor showed the new process at 0.2% CPU in a single snapshot; this is not a sustained performance measurement. The current settings hash was unchanged across that reload, with volume and AirPods activities enabled and the app unpaused. Both temporary probe startup switches were absent.

The user then confirmed keyboard volume replacement works, while AirPods swipes display both Dynamite's volume pill and the native macOS popup. Swipe detection and custom presentation therefore work; native suppression remains broken. The Mac still runs 27.2 build 26B123. Recent system logs show ControlCenter creating and updating a `VolumeSystemBannerContent` assertion, MenuBarAgent hosting its banner scene, and normal timeout teardown. This is the same native host path investigated earlier. Its log category is `system-banners`; a query using `systemBanners` misses those records. System logs alone cannot show Dynamite's AX call results, so no new claim about a specific hide attempt follows from this capture. No update was published.
