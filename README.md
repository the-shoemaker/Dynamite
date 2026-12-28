# Dynamite

![Dynamite: compact volume feedback in the MacBook notch](docs/images/showcase-hero.png)

**Dynamite shows volume, brightness, battery, Focus and other status changes in your Mac's notch.** On displays without a notch, it uses a small floating pill.

[**Download 1.2.1**](https://github.com/the-shoemaker/Dynamite/releases/latest) · [Website (German)](https://nsbmedia.ch/apps/dynamite) · [Report a problem](https://github.com/the-shoemaker/Dynamite/issues)

Free and open source · Apple Silicon · macOS 14 or later, tested on macOS 27 · Signed and notarized by Apple

```sh
brew tap the-shoemaker/tap && brew trust --cask the-shoemaker/tap/dynamite && brew install --cask the-shoemaker/tap/dynamite
```

## What you can do with it

**See what just changed**
- Volume, display brightness and keyboard brightness, including supported external displays and AirPods volume swipes
- Microphone muted or unmuted, Caps Lock, and Focus on or off
- Wi-Fi, Personal Hotspot and Bluetooth connections, and when your internet goes down or comes back

**Keep an eye on batteries**
- Charging, charge target, low battery and Low Power Mode
- AirPods battery on connection, with the case level if you want it
- Separate low-battery warnings for the earbuds and the case, each with its own level
- Optional progress bars that can appear full at your charge target

**Act without opening another app**
- Pause, resume, repeat or stop a Clock timer
- Open a file you received with AirDrop, or show it in Finder

**Make it yours**
- Turn each activity on or off and choose how long it stays, from half a second to an hour
- Show activities such as Battery with a global shortcut
- Show the date and time on demand, every hour or at your own interval
- Use it in English or German. It follows the language of your Mac

![Microphone mute, Focus, AirPods battery and Low Power Mode in external-display pills](docs/images/showcase-status.png)

![Expanded Clock timer and completed AirDrop controls, rendered with sample data](docs/images/showcase-actions.png)

## Install

Use the Homebrew command above, or install it yourself:

1. Download the ZIP from [Releases](https://github.com/the-shoemaker/Dynamite/releases/latest) and unzip it.
2. Move **Dynamite.app** to **Applications** before you open it.
3. Open it and follow the short setup. You can change permissions later in Settings → Integrations, and see the setup again from Settings → General.

**Updates:** the setup asks once whether Dynamite may look for new versions by itself. You can change that in About, or choose Check Now there. `brew upgrade --cask the-shoemaker/tap/dynamite` works too.

Coming from 1.0.8 or older? macOS may ask for Accessibility and other permissions once more because the app's signature changed in 1.0.9. Your settings are kept.

## Permissions

| Access | Used for |
| --- | --- |
| Accessibility | Replacing the volume and brightness popups, Caps Lock, Clock controls |
| Full Disk Access, optional | Reading the Focus state, which macOS keeps in a protected file. macOS only offers this as access to the whole disk. |
| Downloads, optional | Noticing files received with AirDrop. Dynamite does not read their contents. |
| Bluetooth, if macOS asks | Connection and battery status of your accessories |

## Privacy

Dynamite has no account, analytics or tracking. It never records microphone audio. The [full privacy policy](https://nsbmedia.ch/datenschutz/dynamite) is in German and English.

It uses the network for three things:
- **Internet status:** while the offline or online activity is on, it pings `9.9.9.9` (Quad9). You can enter another address in Settings.
- **Updates:** it asks GitHub for new versions when you check, or once a day if you allow that in the setup or in About.
- **Notices:** only with automatic checks on, it looks for a small file with important notices on nsbmedia.ch when you open the settings or the menu, once a day at most. The server sees your IP address and the name of the file.

## Native popups

Dynamite hides Apple's popup when it shows its own. This depends on private parts of macOS, so results differ by version:

| | macOS 27.3 | macOS 27.2 |
| --- | --- | --- |
| Volume | Hidden; a very brief flicker is possible | Can appear next to Dynamite |
| AirPods connection | Uses the same method; not yet confirmed in everyday use | Can appear next to Dynamite |
| Focus and low battery | Uses the same method; not yet confirmed in everyday use | Can appear next to Dynamite |

A popup with a button, such as turning on Low Power Mode, always stays. The details are in the [27.3 test notes](docs/macos-27.3-native-popups-2026-12-15.md).

## Known limits

- **AirDrop:** only completed files received in Downloads. Requests and progress still use Apple's windows.
- **Clock:** the controls work in every language of the Clock app, but have only been tried in English. If several timers finish together, only the first uses Dynamite.
- **AirPods:** which battery values are available depends on the model and firmware.
- **External displays:** brightness works with supported displays and compatible MonitorControl profiles. Other displays keep their normal handling.
- **Internet status:** if your network blocks ping, Dynamite can show offline although the internet works. Choose another address in that case.
- **Older macOS:** versions 14 to 26 are supported by the build but have not been tested.

When you [report a problem](https://github.com/the-shoemaker/Dynamite/issues), please include your macOS version, Mac model, displays and the steps to repeat it. Remove private file names from screenshots.

## Resource use

Dynamite waits for system events and does almost nothing in between. A development build shortly before 1.1.0 used 38 seconds of CPU time in almost 11 hours on the development Mac, about 0.1% of one core, with 30 MB of memory. Your numbers depend on your Mac and the activities you use.

Timers run only while you use the feature behind them: the internet check, a running Clock timer, a date and time schedule, and AirPods battery levels once a minute while a low-battery warning is on.

If something seems off, General in Settings has a [12-hour performance test](docs/performance-diagnostic.md) that stays on your Mac. Past investigations are in [docs](docs).

## Build from source

You need macOS with Xcode or its Command Line Tools.

```sh
./scripts/test.sh                 # run all checks
./scripts/build.sh                # build and install in /Applications
./scripts/build.sh --no-install   # build only
```

Local builds don't contact the update feed. `scripts/setup-signing.sh` creates a local signing identity, so that macOS keeps your permissions between builds. `scripts/clean-build.sh` frees up build caches.

More: [architecture](docs/architecture.md), [platform support](docs/platform-support.md), [making a release](docs/releases.md). The images above are rendered from the app's real views with sample data by `scripts/render-showcase.sh`.

## License

Dynamite is released under the [WTFPL v2](LICENSE). It includes [Sparkle](https://sparkle-project.org) for updates, under Sparkle's own license, which ships inside the app as `Sparkle-LICENSE.txt`.
