#!/bin/zsh
# Build, notarize, publish, update the tap, then publish the signed stable feed.
set -euo pipefail
ROOT="${0:A:h:h}"
cd "$ROOT"
source scripts/release-config.sh
DRY_RUN="${1:-}"
[[ $# -le 1 && ( -z "$DRY_RUN" || "$DRY_RUN" == --dry-run ) ]] || {
  print -u2 'Usage: scripts/release.sh [--dry-run]'; exit 2
}
fail() { print -u2 -- "Release stopped: $*"; exit 1; }
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export DYNOMITE_BUILD_CACHE="${DYNOMITE_BUILD_CACHE:-$HOME/Library/Caches/Dynamite-build}"
export DYNOMITE_BUILD_CACHE="${DYNOMITE_BUILD_CACHE:A}"
export DYNOMITE_BUILD_OUTPUT="$DYNOMITE_BUILD_CACHE/release-stage"
NOTARY_PROFILE="${NOTARY_PROFILE:-dynamite-notary}"
VERSION="$DYNOMITE_VERSION"
BUILD="$DYNOMITE_BUILD_NUMBER"
SOURCE_COMMIT="$(git rev-parse HEAD)"
[[ -z "$(git status --porcelain)" || "$DRY_RUN" == --dry-run ]] || fail 'Commit the release changes first'
export DYNOMITE_SIGN_IDENTITY="${DYNOMITE_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | grep 'Developer ID Application' | head -1 | sed -E 's/.*"(.*)".*/\1/' || true)}"
[[ "$DYNOMITE_SIGN_IDENTITY" == Developer\ ID\ Application:* ]] || fail 'A Developer ID Application identity is required'

DIST_ROOT="${DYNOMITE_RELEASE_DIR:-$HOME/Library/Caches/Dynamite-releases}"
mkdir -p "$DIST_ROOT/$VERSION"
DIST="$(mktemp -d "$DIST_ROOT/$VERSION/run.XXXXXX")"
WORK_TMP="$DIST/.temporary"
mkdir -p "$WORK_TMP"
cleanup() {
  local result=$1
  if (( result != 0 )) && [[ -d "$WORK_TMP/tap/.git" ]]; then
    mv "$WORK_TMP/tap" "$DIST/tap-recovery"
  fi
  rm -rf -- "$WORK_TMP"
}
trap 'cleanup $?' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
print -r -- "$SOURCE_COMMIT" > "$DIST/source-commit.txt"

scripts/build.sh --no-install
APP="$DYNOMITE_BUILD_OUTPUT/Dynamite.app"
SPARKLE_BIN="$DYNOMITE_BUILD_CACHE/artifacts/sparkle/Sparkle/bin"
PUBLIC_KEY="$("$SPARKLE_BIN/generate_keys" --account dynamite-updates -p)"
[[ "$PUBLIC_KEY" == "$DYNOMITE_UPDATE_PUBLIC_KEY" ]] || fail 'The existing Dynamite update key is missing or does not match'
codesign --verify --deep --strict "$APP"

SUBMISSION="$WORK_TMP/notary-submission.zip"
ditto -c -k --keepParent "$APP" "$SUBMISSION"
NOTARY_RESULT=0
xcrun notarytool submit "$SUBMISSION" --keychain-profile "$NOTARY_PROFILE" --wait \
  --output-format json > "$DIST/notarization.json" || NOTARY_RESULT=$?
NOTARY_STATUS="$(plutil -extract status raw -o - "$DIST/notarization.json" 2>/dev/null || true)"
if (( NOTARY_RESULT != 0 )) || [[ "$NOTARY_STATUS" != Accepted ]]; then
  mv "$SUBMISSION" "$DIST/notary-submission.zip"
  NOTARY_ID="$(plutil -extract id raw -o - "$DIST/notarization.json" 2>/dev/null || true)"
  if [[ -n "$NOTARY_ID" ]]; then
    xcrun notarytool log "$NOTARY_ID" --keychain-profile "$NOTARY_PROFILE" "$DIST/notarization-log.json" || true
  fi
  fail "Notarization failed; submission and diagnostics retained in $DIST"
fi
xcrun stapler staple "$APP"

DOWNLOAD_PREFIX="https://github.com/$DYNOMITE_GITHUB_REPO/releases/download/v$VERSION/"
scripts/prepare-update.sh "$APP" "$DIST" "$DOWNLOAD_PREFIX"
ZIP="$DIST/Dynamite-$BUILD.zip"
python3 scripts/merge-appcast.py "$ROOT/appcast.xml" "$DIST/appcast.xml" "$VERSION" "$BUILD" "${DOWNLOAD_PREFIX}Dynamite-$BUILD.zip" "release-notes/$VERSION.md"
"$SPARKLE_BIN/sign_update" --account dynamite-updates "$DIST/appcast.xml"
"$SPARKLE_BIN/sign_update" --account dynamite-updates --verify "$DIST/appcast.xml"
ARCHIVE_SIGNATURE="$(python3 - "$ZIP" "$DIST/appcast.xml" "$VERSION" "$BUILD" \
  "$DYNOMITE_UPDATE_PUBLIC_KEY" "$DYNOMITE_FEED_URL" "${DOWNLOAD_PREFIX}Dynamite-$BUILD.zip" <<'PY'
import plistlib, sys, xml.etree.ElementTree as ET, zipfile
from pathlib import Path
archive, feed, version, build, key, feed_url, download_url = sys.argv[1:]
ns = '{http://www.andymatuschak.org/xml-namespaces/sparkle}'
item = ET.parse(feed).find('./channel/item')
assert item is not None and item.findtext(ns + 'version') == build
assert item.findtext(ns + 'shortVersionString') == version
assert item.findtext(ns + 'hardwareRequirements') == 'arm64'
enclosure = item.find('enclosure')
assert enclosure is not None and enclosure.get('url') == download_url
assert int(enclosure.get('length')) == Path(archive).stat().st_size
with zipfile.ZipFile(archive) as bundle:
    info = plistlib.loads(bundle.read('Dynamite.app/Contents/Info.plist'))
assert info['CFBundleIdentifier'] == 'com.dan.dynomite'
assert info['CFBundleShortVersionString'] == version and info['CFBundleVersion'] == build
assert info['SUPublicEDKey'] == key and info['SUFeedURL'] == feed_url
assert item.findtext(ns + 'minimumSystemVersion') == info['LSMinimumSystemVersion']
print(enclosure.attrib[ns + 'edSignature'])
PY
)"
"$SPARKLE_BIN/sign_update" --account dynamite-updates --verify "$ZIP" "$ARCHIVE_SIGNATURE"
spctl -a -vv --type execute "$APP"
SHA="$(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
print -r -- "$SHA  Dynamite-$BUILD.zip" > "$DIST/SHA256SUMS.txt"
sed -e "s/__VERSION__/$VERSION/g" -e "s/__BUILD__/$BUILD/g" \
  -e "s/__SHA256__/$SHA/g" -e "s#__REPO__#$DYNOMITE_GITHUB_REPO#g" \
  packaging/homebrew/dynamite.rb > "$DIST/dynamite.rb"
if [[ "$DRY_RUN" == --dry-run ]]; then
  print "Dry run passed. Artifacts retained in $DIST"
  exit 0
fi

# The same file under a fixed name, so releases/latest/download/Dynamite.zip always works.
cp "$ZIP" "$DIST/Dynamite.zip"
gh release create "v$VERSION" "$ZIP" "$DIST/Dynamite.zip" "$DIST/appcast.xml" "$DIST/SHA256SUMS.txt" \
  --repo "$DYNOMITE_GITHUB_REPO" --target "$SOURCE_COMMIT" --title "Dynamite $VERSION" \
  --notes-file "release-notes/$VERSION.md" --latest
# Never publish a feed that points to an unavailable or different archive.
curl --fail --silent --show-error --location --retry 8 --retry-delay 3 --retry-all-errors \
  --max-time 30 --retry-max-time 90 "${DOWNLOAD_PREFIX}Dynamite-$BUILD.zip" -o "$WORK_TMP/published.zip"
[[ "$(shasum -a 256 "$WORK_TMP/published.zip" | cut -d' ' -f1)" == "$SHA" ]] || fail 'Published ZIP checksum mismatch'

TAP="$WORK_TMP/tap"
gh repo clone "$DYNOMITE_HOMEBREW_TAP" "$TAP" -- --depth 1
mkdir -p "$TAP/Casks"
cp "$DIST/dynamite.rb" "$TAP/Casks/dynamite.rb"
git -C "$TAP" add Casks/dynamite.rb
git -C "$TAP" -c user.name="$(git config user.name)" -c user.email="$(git config user.email)" \
  commit -m "dynamite $VERSION (notarized)"
git -C "$TAP" -c credential.helper= -c 'credential.helper=!gh auth git-credential' push

cp "$DIST/appcast.xml" "$ROOT/appcast.xml"
git add appcast.xml
git commit -m "Publish signed Dynamite $VERSION notarized update feed"
git -c credential.helper= -c 'credential.helper=!gh auth git-credential' push
print "Published notarized Dynamite $VERSION, Homebrew cask, and the existing stable update feed."
print "Artifacts retained in $DIST"
