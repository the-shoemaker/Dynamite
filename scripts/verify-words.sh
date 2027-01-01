#!/bin/zsh
# Compares the texts the compiler finds in the code with Resources/de.lproj. Run after a build or test, which leave the modules it needs.
set -euo pipefail
cd "${0:A:h:h}"
build_cache="${DYNOMITE_BUILD_CACHE:-$HOME/Library/Caches/Dynamite-build}"
build_cache="${build_cache:A}"
work="$(mktemp -d "${TMPDIR:-/tmp}/dynamite-words.XXXXXX")"
trap 'rm -rf "$work"' EXIT
products=("$build_cache"/arm64-apple-macosx/{debug,release}/Sparkle.framework(N) "$build_cache"/x86_64-apple-macosx/{debug,release}/Sparkle.framework(N))
(( $#products )) || { print -u2 'FAIL: build or test first'; exit 1; }
products="${products[1]:h}"
extract() { # module, files...
    local module="$1"; shift
    mkdir -p "$work/$module"
    swiftc -swift-version 5 -module-cache-path "$build_cache/clang-cache" -module-name "$module" -parse-as-library -suppress-warnings \
        -I "$work/modules" -I "$products/Modules" -F "$products" -emit-module -emit-module-path "$work/modules/$module.swiftmodule" \
        -emit-localized-strings -emit-localized-strings-path "$work/$module" "$@"
}
mkdir -p "$work/modules"
extract IslandCore Sources/IslandCore/**/*.swift
extract MacAppUpdates Sources/MacAppUpdates/**/*.swift
extract Dynamite Sources/Dynamite/**/*.swift
python3 scripts/verify-words.py "$work"
