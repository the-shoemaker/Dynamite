#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
# Keep downloaded dependencies and the packaged app; discard rebuildable outputs.
build_cache="${DYNOMITE_BUILD_CACHE:-$HOME/Library/Caches/Dynamite-build}"
build_cache="${build_cache:A}"
swift package --disable-sandbox --scratch-path "$build_cache" --cache-path "$build_cache/package-cache" clean
print 'Removed compiler caches and build intermediates. Kept dependencies and build/Dynamite.app.'
