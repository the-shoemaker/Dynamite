#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
swift -module-cache-path "${DYNOMITE_BUILD_CACHE:-$HOME/Library/Caches/Dynamite-build}/clang-cache" scripts/verify-icon.swift "${1:-Resources/Dynamite.icns}"
