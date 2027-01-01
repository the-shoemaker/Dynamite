#!/bin/zsh
# Builds a copy of Dynamite that takes pictures of its settings and opens every search entry. The installed app stays as it is.
# Then: Dynamite --pictures=DIR --only=pages,details,spots,way,speed,turn,slide,welcome,menu,web,answer,keys [--small] [-AppleLanguages "(de)"]
# It shares the settings of the real app: `defaults export com.dan.dynomite FILE` before, `defaults import` after.
set -euo pipefail
cd "${0:A:h:h:h}"
work="$HOME/Library/Caches/Dynamite-build/pictures"
mkdir -p "$work/tree"
rsync -a --delete --exclude .build --exclude build --exclude .git ./ "$work/tree/"
python3 scripts/dev/pictures.py "$work/tree"
cd "$work/tree"
DYNOMITE_BUILD_CACHE="$work/cache" DYNOMITE_BUILD_OUTPUT="$work/out" ./scripts/build.sh --no-install
