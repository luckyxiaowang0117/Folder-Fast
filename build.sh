#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source ./toolchain.sh
source ./signing.sh
select_development_identity
swift build -c release --product QuickFolderBar -Xswiftc -strict-concurrency=complete
bin="$(swift build -c release --show-bin-path)"
mkdir -p dist
stage="$(mktemp -d "$PWD/.build/package.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/QuickFolderBar.app"
./make-icon.sh
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 644 .build/AppIcon.icns "$app/Contents/Resources/"
install -m 755 "$bin/QuickFolderBar" "$app/Contents/MacOS/"
install -m 644 QuickFolderBar/Info.plist "$app/Contents/"
plutil -lint "$app/Contents/Info.plist" QuickFolderBar/QuickFolderBar.entitlements
./build-extension.sh
prepare_menu_group "$stage" "$app" Menu
embed_menu_extension "$app"
sign_development_app "$app"
if [[ -e dist/QuickFolderBar.app ]]; then
    mv dist/QuickFolderBar.app "$stage/previous.app"
fi
mv "$app" dist/
echo "已生成 $PWD/dist/QuickFolderBar.app"
