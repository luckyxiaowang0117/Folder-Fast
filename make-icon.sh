#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
icon=.build/AppIcon.icns
if [[ ! -s "$icon" || Assets/QuickFolderBar.png -nt "$icon" || "$0" -nt "$icon" ]]; then
    stage="$(mktemp -d "$PWD/.build/icon.XXXXXX")"
    trap 'rm -rf "$stage"' EXIT
    setdir="$stage/AppIcon.iconset"
    mkdir "$setdir"
    for size in 16 32 128 256 512; do
        sips -z "$size" "$size" Assets/QuickFolderBar.png --out "$setdir/icon_${size}x${size}.png" >/dev/null
        sips -z "$((size*2))" "$((size*2))" Assets/QuickFolderBar.png --out "$setdir/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil --convert icns "$setdir" --output "$stage/AppIcon.icns"
    mv "$stage/AppIcon.icns" "$icon"
fi
