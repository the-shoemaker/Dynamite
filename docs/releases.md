# Releases

Public releases live at https://github.com/the-shoemaker/Dynamite/releases. Version 1.0.9 starts Developer ID signed, Apple-notarized distribution with a stapled ticket. Earlier releases retain their historical local signatures. The existing Sparkle key and stable feed stay unchanged so those installations can verify the notarized update. Changing the Apple signing identity may require users to grant privacy permissions again.

## Build a release

The public feed URL, verification key and versions live in `scripts/release-config.sh`. Increase both `DYNOMITE_VERSION` and `DYNOMITE_BUILD_NUMBER` for every update. Bug fixes normally increment the patch version, for example 1.0.1 to 1.0.2, as well as the monotonically increasing build number. Do not ship an update distinguished only by the parenthesized build number. Keep the bundle identifier stable.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
export NOTARY_PROFILE=dynamite-notary
# Optional: dedicated directories outside the checkout.
export DYNOMITE_BUILD_CACHE=/path/to/temporary-build-cache
export DYNOMITE_RELEASE_DIR=/path/to/retained-release-artifacts
./scripts/test.sh
./scripts/release.sh --dry-run
./scripts/release.sh
```

The release Mac needs a Developer ID Application identity, GitHub CLI access to both the source and `the-shoemaker/homebrew-tap`, and notarization credentials stored with `xcrun notarytool store-credentials dynamite-notary`. Enter the Apple Account, Team ID and app-specific password at its prompts; never save them in the repo. `NOTARY_PROFILE` may name another existing profile for the same developer team.

The release script signs Sparkle's XPC services, updater helpers, framework and main app inside-out with hardened runtime and secure timestamps. It submits to Apple's notary service, staples the accepted ticket, validates with Gatekeeper/stapler, and packages the stapled app. Rejected submissions and notary diagnostics are retained for recovery. Each run gets a separate artifact directory; scoped exit handlers remove disposable submission and tap files and retain failed tap checkouts when needed.

It signs the archive and the merged appcast with the existing `dynamite-updates` Keychain account. `--dry-run` stops before publication. A real run creates the GitHub release, downloads and verifies its SHA-256, updates `Casks/dynamite.rb` in the tap, then commits the signed stable feed. Previous appcast entries are preserved. The lower-level `prepare-update.sh` remains available for local packaging; its historical `--unnotarized` flags are not used by the notarized release workflow.

When changing the icon, run `scripts/render-icon.sh` and commit the generated `Resources/Dynamite.icns`. This renders explicit pixels, creates all ten standard/Retina PNGs and compiles them with Apple's `iconutil`. Do not construct ICNS chunks by hand. `scripts/verify-icon.sh` decodes every representation and checks the pill, background, indicator and transparent corners; the full test suite runs it too. These tools may need to run outside a restricted sandbox on macOS.

The GitHub release targets the full source commit SHA and includes `Dynamite-<build>.zip`, `appcast.xml` and `SHA256SUMS.txt`. Apple Silicon requirements are included in the signed feed. The raw `main` branch appcast remains the stable feed URL. Do not rename or replace an archive after signing it, and re-sign the feed after any edit.

The notes of every version exist twice: `release-notes/X.Y.Z.md`, which is also the text on GitHub, and `release-notes/de/X.Y.Z.md`. Both use the headings `### New`, `### Better` and `### Fixed`; a test compares them. The first line holds day and time in Swiss time and the headline: `<!-- 2026-12-28 07:43 | Headline -->`. Write the time (`TZ=Europe/Zurich date '+%Y-%m-%d %H:%M'`) in the last commit before the build. The feed gets both, and Sparkle shows the one in the language of the app.

`configure-updates.py` stops a build whose number is lower than the newest one in `appcast.xml`; otherwise the app would offer an older version as an update. `scripts/sparkle-words` takes the dashes out of Sparkle's own texts before signing.

## Release without a Developer ID certificate on this Mac

`release.sh` needs the certificate on the Mac it runs on. When another Mac signs, the `apple-release` skill builds the pushed tag there:

```sh
apple-release notarize --repo the-shoemaker/Dynamite --ref v1.2.4 --out dist --app out/Dynamite.app --build '
  source scripts/release-config.sh
  DYNOMITE_BUILD_CACHE="$PWD/out-cache" DYNOMITE_BUILD_OUTPUT="$PWD/out" scripts/build.sh --no-install
  codesign --force --sign - out/Dynamite.app'
```

The last line drops the local-only library-validation entitlement; the public app must not have it. Continue here with the stapled app: `prepare-update.sh`, `merge-appcast.py` with the release notes, `sign_update` on the feed, the GitHub release with `Dynamite-<build>.zip`, the same file as `Dynamite.zip`, `appcast.xml` and `SHA256SUMS.txt`, the Homebrew cask, and last the feed on `main`.

## Signing keys

The Ed25519 private update key stays in the maintainer's Keychain under account `dynamite-updates`. Only the public key belongs in source control. Keep a secure backup outside the repository. Do not paste a private key into a command line, issue, build log or chat.

When moving releases to another Mac, export this account with Sparkle's `generate_keys --account dynamite-updates -x /secure/path/backup.txt`, transfer the file securely, and import it with `generate_keys --account dynamite-updates -f /secure/path/backup.txt`. Verify that `-p` prints the public key in `scripts/release-config.sh`. A newly generated replacement key would strand existing installations; preserve the original key during the notarization transition.

Apple app signing and Sparkle update signing serve different purposes. The local development keychain used by `scripts/build.sh` stays outside the repository; normal local builds can continue using it. Distribution builds set `DYNOMITE_SIGN_IDENTITY` to Developer ID Application and retain the bundle identifier `com.dan.dynomite`. Do not send signing credentials to testers.

The first public beta is the starting point for future updates. Before shipping a later update, test the actual upgrade from this beta, including cancellation, relaunch, permission retention and login startup. A successful archive-signature check does not prove the entire updater flow works on another Mac.

## Verification checklist

- Run all automated checks and verify the final app with `codesign --verify --deep --strict`.
- Extract the ZIP to a fresh directory and verify that copy too.
- Verify the archive signature with Sparkle's `sign_update --account dynamite-updates --verify` and the enclosure signature.
- Check feed version, HTTPS download URL, archive length, minimum OS and architecture.
- Check the bundle and publishable source for private paths, device names, diagnostics and credentials.
- Download the hosted archive and compare its SHA-256 to the original.
- Test first launch on a separate Mac with Gatekeeper enabled and a fresh user's permissions. Document what has and has not been tested.

For a notarized release, sign with Developer ID Application and the required hardened-runtime configuration, submit with `notarytool`, staple the accepted ticket, and assess with Gatekeeper before archiving. Revalidate private integrations under that configuration.

References: [Sparkle publishing](https://sparkle-project.org/documentation/publishing/), [Apple Developer ID](https://developer.apple.com/developer-id/), [Apple Open Anyway instructions](https://support.apple.com/102445).
