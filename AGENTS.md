# Dynamite

- Run `./scripts/test.sh` before finishing a change. `./scripts/build.sh` installs a local build in /Applications.
- Idle work must stay near zero: use events, not polling. Every retry, child process and stored list needs a limit.

## Releases

- Use the `apple-release` skill for every release, together with `docs/releases.md`. macOS only: GitHub and Homebrew, tag `vX.Y.Z`.
- Raise the version and the build number in `scripts/release-config.sh`, and add `release-notes/X.Y.Z.md`.
- Third number: fixes and polish. Second: new features. First: large redesign or breaking change.
- After finishing work, compare with the last release tag. If a release is worthwhile, recommend it with version number and reason, then wait. Never raise the version, tag or publish without the user's OK.
- "Just release the Mac version" means a quick macOS release with the third number raised.
- All public texts (README, release notes, app): no em or en dashes, plain wording. Details: "Writing" in the `apple-release` skill.
- Settings, About page and release notes in the app follow `references/app-settings.md` in the `apple-release` skill, like viebTune and viebView. Check its list after every change there. New settings also need an entry in `SettingsFinder.swift` and a matching `.spot`.
- Sparkle: key account `dynamite-updates`, feed `appcast.xml` on `main`. Never change the key, bundle ID or feed address. Publish the feed last.
