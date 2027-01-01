#!/bin/zsh
# Updates a copy of an older public Dynamite from the live feed, without a window: update-test.sh /path/to/old/Dynamite.app
# Quit the installed Dynamite first. Back up its settings as in pictures.sh.
set -euo pipefail
cd "${0:A:h:h:h}"
app="${1:?path of the old app}"
cache="${DYNOMITE_BUILD_CACHE:-$HOME/Library/Caches/Dynamite-build}"
sparkle="$(find "$cache/artifacts/sparkle" -type d -name 'macos-*' -path '*Sparkle.xcframework*' | head -1)"
swiftc -O scripts/dev/update-test.swift -F "$sparkle" -framework Sparkle -Xlinker -rpath -Xlinker "$sparkle" -o "$cache/update-test"
[[ "$app" == --build-only ]] || "$cache/update-test" "${app:A}"
