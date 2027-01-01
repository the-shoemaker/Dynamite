#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
wireless_test_dir="$(mktemp -d)"
trap 'rm -rf "$wireless_test_dir"' EXIT
swiftc -module-cache-path "${DYNOMITE_BUILD_CACHE:-$HOME/Library/Caches/Dynamite-build}/clang-cache" -emit-library -emit-module -module-name IslandCore Sources/IslandCore/*.swift -emit-module-path "$wireless_test_dir/IslandCore.swiftmodule" -o "$wireless_test_dir/libIslandCore.dylib"
swiftc -module-cache-path "${DYNOMITE_BUILD_CACHE:-$HOME/Library/Caches/Dynamite-build}/clang-cache" -I "$wireless_test_dir" -L "$wireless_test_dir" -lIslandCore -Xlinker -rpath -Xlinker "$wireless_test_dir" Sources/Dynamite/WirelessMonitor.swift scripts/verify-wireless-lifecycle.swift -o "$wireless_test_dir/verify-wireless"
"$wireless_test_dir/verify-wireless"
