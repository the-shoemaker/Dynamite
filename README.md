# Dynamite

![Dynamite: compact volume feedback in the MacBook notch](docs/images/showcase-hero.png)

Dynamite turns volume, brightness, Focus changes and other everyday status updates into compact, animated feedback.

Built with SwiftUI and AppKit, with a floating pill for displays without a notch.

**1.0.10 · Apple Silicon · Developer ID signed and Apple-notarized**

[Download Dynamite](https://github.com/the-shoemaker/Dynamite/releases/latest) · [Report a problem](https://github.com/the-shoemaker/Dynamite/issues)

## What it does

- Volume and brightness feedback, including supported external displays and AirPods volume gestures.
- Keyboard brightness feedback, with optional integration for the Raycast keyboard brightness helper.
- Optional progress bars for volume, display and keyboard brightness, battery alerts and Clock timers.
- Microphone mute and unmute feedback for the default Mac input, including input volume set to zero.
- Caps Lock, charging, battery and Low Power Mode status.
- Global shortcuts for activities such as Battery, with a duration override for each shortcut.
- A compact date and time display on demand, hourly or at a custom interval.
- Focus changes, Bluetooth connections and real AirPods battery readings when available.
- Clock countdowns with pause/resume and expanded Repeat/Stop controls when a timer finishes.
- Completed AirDrop receipts with Open and Show in Finder.
- Independent internet offline/online alerts, with an optional persistent offline indicator. Brief alerts replace the top status, then restore it. Additional long-running activities use lower pills.
- Adjustable durations from half a second to an hour, display previews, optional login startup and independent activity switches.

Dynamite hides recognized native popups when its replacement is available. Some integrations depend on private macOS interfaces, so replacement is not guaranteed on every system. AirDrop requests and transfer progress still use Apple's UI.

![Microphone mute, Focus, AirPods battery and Low Power Mode in external-display pills](docs/images/showcase-status.png)

![Expanded Clock timer and completed AirDrop controls, rendered with sample data](docs/images/showcase-actions.png)

## Install

With Homebrew:

```sh
brew install --cask the-shoemaker/tap/dynamite
```

Or install manually:

1. Download the ZIP from [Releases](https://github.com/the-shoemaker/Dynamite/releases) and unzip it.
2. Move **Dynamite.app** to **Applications** before launching or granting permissions.
3. Open it and confirm the normal downloaded-app prompt if macOS shows one.
4. Follow Permission setup. Optional integrations can be enabled later from Settings → Integrations.

Version 1.0.10 is signed with Developer ID Application, notarized by Apple, and includes a stapled notarization ticket. It passes Gatekeeper without an Open Anyway exception. You do not need a paid developer account to use it or grant its permissions.

When upgrading from 1.0.8 or an older locally signed build, macOS may ask you to grant Accessibility and other permissions again because the app's Apple signing identity changed. Your Dynamite settings are preserved. See [Permissions](#permissions) if an integration needs access again.

This archive contains an **Apple Silicon executable**. Intel Macs are not supported. The deployment minimum is macOS 14, but testing has been on macOS 27; a recipient has confirmed installation on another Mac, while older macOS versions and the full permission/update flow still need verification. Private integrations are not guaranteed across all macOS versions.

## Permissions

| Access | Used for |
| --- | --- |
| Accessibility | Media-key replacement, Caps Lock observation, Clock controls and recognized native-popup handling. |
| Full Disk Access, optional | Reading the protected Focus state file. macOS grants broader access than this one file. |
| Downloads, optional | Detecting completed AirDrop files and offering file actions. File contents are not read. |
| Bluetooth, if macOS requests it | Accessory connection and battery status. |

Permissions belong to each Mac and user. They do not travel with the download. Setup checks current access and offers an optional Open at login switch. Reopen it in Integrations if needed. Microphone status uses Core Audio properties; Dynamite does not record microphone audio or follow a call app's independent mute button.

## Known issues and limits

- The Settings toolbar can briefly show an overflow button when expanding the sidebar. This visual issue is still being worked on.
- The native AirPods connection and swipe volume popups can appear alongside Dynamite on macOS 27.2.
- Clock and Focus use undocumented state formats. Some Clock controls currently depend on English labels. Other languages need testing. One finished Clock timer uses Dynamite's action card; additional simultaneous alerts keep their native controls.
- AirDrop supports **completed files received in Downloads**, not incoming acceptance, live progress, outgoing transfers or items opened directly in another app.
- AirPods battery availability varies by model and firmware. The optional case percentage appears when the device reports it.
- External brightness depends on supported hardware and compatible MonitorControl profiles. Unsupported controls fall back to their existing handling.
- The low-battery reminder is additional feedback. Apple's critical-battery warning remains enabled.
- Upgrades from the older locally signed releases may need fresh privacy grants after the transition to Developer ID signing.

For a useful bug report, include your macOS version, Mac model, display setup, the affected activity and reproduction steps. Avoid posting device addresses, private filenames or unredacted notification screenshots.

Activities are grouped into collapsible sections. Macs without an internal battery hide battery activities and their previews; AirPods battery feedback remains available.

Internet offline and Internet online are separate, optional switches in Activities. Offline is red for the selected duration, or purple with Keep visible while offline. Either indication clears when the connection changes, even if its duration has not expired. The shared ping target defaults to Quad9's `9.9.9.9` and has Apply and Reset controls. The IPv4 address must respond to ICMP ping; a blocked or unreachable target can appear offline even if other internet services work. Wi-Fi and Hotspot confirmations describe the link and take precedence over a duplicate online confirmation during reconnect.

## Resource use

Dynamite is designed for low idle overhead. It uses native windows and event-driven observers where possible, with no web runtime. Animations and active integrations still consume CPU. Earlier local measurements are documented in [performance notes](docs/performance-2026-09-20.md); they are not a battery-life guarantee or a measurement of every Mac and workload.

Version 0.1.1 fixed a microphone observer loop. Version 0.1.2 fixes a separate output-volume callback loop, coalesces repeated device notifications, and cleans up stale observer work. See the [observer audit](docs/observer-audit-2026-09-22.md). Automated lifecycle and stress tests cover notification bursts and repeated device changes. Longer real-world operation and other Macs still need testing.

Version 0.1.3 prevents completed AirDrop cards from returning after received files are renamed, copied, or updated. Late files in the same receipt update an open card without reopening a dismissed card. It also rebuilds the app icon with all standard and Retina sizes. See the [AirDrop and icon audit](docs/airdrop-icon-audit-2026-10-02.md).

Version 1.0.1 replaces the Wi-Fi watcher's CoreWLAN event subscriptions after a captured reconnect loop caused severe CPU use. Passive SystemConfiguration notifications preserve connection alerts without polling. See the [energy hotfix and verification](docs/wifi-energy-hotfix-2026-10-18.md).

About includes an optional [12-hour performance diagnostic](docs/performance-diagnostic.md). It records local CPU and memory counters and captures a bounded stack sample if sustained load occurs. Nothing is uploaded automatically.

## Updates

Release builds use Sparkle with an HTTPS feed and Ed25519-signed update archives. Check for Updates is in About; automatic checks are optional. The public verification key is included in the app, while the signing key stays in the maintainer's Keychain. Apple code signing and Sparkle update signing are separate.

The existing update feed and Sparkle verification key are preserved. Its latest release points to the Developer ID signed, notarized ZIP, so existing installations can receive 1.0.10 through Check for Updates. Homebrew installs the same notarized archive; `brew upgrade --cask the-shoemaker/tap/dynamite` also updates it.

Download, verification, installation, cancellation and relaunch have been tested on the development Mac with an earlier development copy upgrading to the published 0.1.4 build. A complete upgrade on a second Mac still needs testing. Manual downloads remain available in Releases.

## Build and test

Use macOS with Xcode or compatible Command Line Tools installed.

```sh
./scripts/test.sh
./scripts/build.sh
```

The build script installs Dynamite in `/Applications/Dynamite.app` and keeps a packaged copy in `build/Dynamite.app`. Use `./scripts/build.sh --no-install` to build only. Local builds without release configuration do not contact an update feed. `scripts/setup-signing.sh` can create a stable local development identity so rebuilding is less disruptive to Accessibility permissions. Never publish its private keychain or password.

For distribution, use `scripts/release.sh` with an existing Developer ID Application identity and a notarization profile. It signs Sparkle's nested helpers with hardened runtime, notarizes and staples the app, verifies the published archive, updates the Homebrew cask, and publishes the signed stable feed. `--dry-run` prepares and verifies artifacts without publishing. `DYNOMITE_BUILD_CACHE` and `DYNOMITE_RELEASE_DIR` place build intermediates and retained release artifacts outside the checkout.

Builds and tests share one SDK module cache and skip source indexing. The packaged executable has debug records and local symbols stripped; the SwiftPM executable keeps them for debugging. Run `./scripts/clean-build.sh` to reclaim compiler caches and intermediates while keeping downloaded dependencies and the packaged app. The next build will take longer.

The showcase images use the actual SwiftUI views with inert sample providers. Regenerate them with `./scripts/render-showcase.sh`; this does not start integrations or change the installed app.

See [release instructions](docs/releases.md), [architecture](docs/architecture.md) and [platform support](docs/platform-support.md) for details.

The [1.0 release audit](docs/1.0-release-audit-2026-10-17.md) records the fixes, verification, and remaining hardware and compatibility checks.

## License

Dynamite is released under the [WTFPL v2](LICENSE).

Sparkle is a separate dependency under its own license, included in the app as `Sparkle-LICENSE.txt`. Third-party license obligations remain applicable to those components.
