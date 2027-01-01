#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
banner_test_dir="$(mktemp -d)"
trap 'rm -rf "$banner_test_dir"' EXIT
swiftc -module-cache-path "${DYNOMITE_BUILD_CACHE:-$HOME/Library/Caches/Dynamite-build}/clang-cache" Sources/Dynamite/NativeBannerPositioner.swift scripts/verify-native-banners.swift -o "$banner_test_dir/verify-native-banners"
"$banner_test_dir/verify-native-banners"
