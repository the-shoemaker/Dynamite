# Dynamite

- Run `./scripts/test.sh` before finishing a change. `./scripts/build.sh` installs a local build in /Applications.
- Idle work must stay near zero: use events, not polling. Every retry, child process and stored list needs a limit.

## Releases

- Use the `apple-release` skill for every release, together with `docs/releases.md`. macOS only: GitHub and Homebrew, tag `vX.Y.Z`.
- Raise the version and the build number in `scripts/release-config.sh`, and add `release-notes/X.Y.Z.md`.
- Third number: fixes and polish. Second: new features. First: large redesign or breaking change.
- After finishing work, compare with the last release tag. If a release is worthwhile, recommend it with version number and reason, then wait. Never raise the version, tag or publish without the user's OK.
- "Just release the Mac version" means a quick macOS release with the third number raised.
- Sparkle: key account `dynamite-updates`, feed `appcast.xml` on `main`. Never change the key, bundle ID or feed address. Publish the feed last.
