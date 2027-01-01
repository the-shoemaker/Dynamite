#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
keyboard_test_dir="$(mktemp -d)"
trap 'rm -rf "$keyboard_test_dir"' EXIT
swiftc -module-cache-path "${DYNOMITE_BUILD_CACHE:-$HOME/Library/Caches/Dynamite-build}/clang-cache" -emit-library -emit-module -module-name IslandCore Sources/IslandCore/*.swift -o "$keyboard_test_dir/libIslandCore.dylib" -emit-module-path "$keyboard_test_dir/IslandCore.swiftmodule"
swiftc -module-cache-path "${DYNOMITE_BUILD_CACHE:-$HOME/Library/Caches/Dynamite-build}/clang-cache" -parse-as-library -I "$keyboard_test_dir" -L "$keyboard_test_dir" -lIslandCore -Xlinker -rpath -Xlinker "$keyboard_test_dir" Sources/Dynamite/KeyboardBacklightController.swift Sources/Dynamite/KeyboardBacklightLifecycle.swift Sources/Dynamite/RaycastKeyboardBrightness.swift Sources/Dynamite/RaycastHelperTrust.swift scripts/verify-keyboard-backlight.swift -o "$keyboard_test_dir/verify-keyboard"
"$keyboard_test_dir/verify-keyboard" "$@"
