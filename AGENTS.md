# Dynamite

- Run `./scripts/test.sh` before finishing a change. `./scripts/build.sh` installs a local build in /Applications.
- Build files go to `~/Library/Caches/Dynamite-build`, never into this synced folder.
- Nothing waits for an animation: what was pressed happens at once, clicks reach the app below as soon as something closes, and a new press turns the movement round where it is. No guessed waits after closing, no locks while something moves. Check changes to the notch with `Dynamite --verify-interruption`. Full rule: AppParts README, "Nothing waits for an animation".
- Idle work must stay near zero: use events, not polling. Every retry, child process and stored list needs a limit.

## Releases

- Use the `apple-release` skill for every release, together with `docs/releases.md`. macOS only: GitHub and Homebrew, tag `vX.Y.Z`.
- Raise the version and the build number in `scripts/release-config.sh`, and add `release-notes/X.Y.Z.md`.
- Third number: fixes and polish. Second: new features. First: large redesign or breaking change.
- After finishing work, compare with the last release tag. If a release is worthwhile, recommend it with version number and reason, then wait. Never raise the version, tag or publish without the user's OK.
- "Just release the Mac version" means a quick macOS release with the third number raised.
- All public texts (README, release notes, app): no em or en dashes, plain wording. Details: "Writing" in the `apple-release` skill.
- Settings, About page and release notes in the app follow `references/app-settings.md` in the `apple-release` skill, like viebTune and viebView. Check its list after every change there. New settings also need an entry in `Settings/SettingsEntries.swift` with English and German search words, and a matching `.partSpot`.
- `Sources/Dynamite/Parts` is a copy of the shared AppParts library (`../../../AppParts`, not in this repo). Never change it here: change the library and run `./parts copy Dynamite`.
- Every text people see is in English and German (`Resources/de.lproj`, "du", ss, no dashes), also search words and `release-notes/de`. `scripts/verify-words.sh` lists what is missing. Dates and times go through `PartDate`.
- Sparkle: key account `dynamite-updates`, feed `appcast.xml` on `main`. Never change the key, bundle ID or feed address. Publish the feed last.
