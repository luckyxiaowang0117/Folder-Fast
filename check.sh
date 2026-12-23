#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source ./toolchain.sh
source ./signing.sh
select_development_identity
swift build --product FolderChecks
bin="$(swift build --show-bin-path)"
stage="$(mktemp -d "$PWD/.build/check.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/FolderChecks.app"
./make-icon.sh
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 644 .build/AppIcon.icns "$app/Contents/Resources/"
install -m 755 "$bin/FolderChecks" "$app/Contents/MacOS/"
install -m 644 Assets/QuickFolderBar.png "$app/Contents/Resources/TestImage.png"
plist="$app/Contents/Info.plist"
cp QuickFolderBar/Info.plist "$plist"
plutil -replace CFBundleExecutable -string FolderChecks "$plist"
plutil -replace CFBundleIdentifier -string local.quickfolderbar.FolderChecks "$plist"
plutil -replace CFBundleName -string FolderChecks "$plist"
prepare_menu_group "$stage" "$app" TestMenu
plutil -remove CFBundleURLTypes "$plist"
sign_development_app "$app"
probe="$stage/MenuProbe.app"
mkdir -p "$probe/Contents/MacOS"
cp "$plist" "$probe/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string local.quickfolderbar.MenuProbe "$probe/Contents/Info.plist"
plutil -replace CFBundleExecutable -string MenuProbe "$probe/Contents/Info.plist"
swiftc -D MENU_PROBE -package-name folder_fast QuickFolderBar/Models/MenuKit.swift FinderExtension/FinderSync.swift FinderExtension/Probe.swift -o "$probe/Contents/MacOS/MenuProbe"
sign_development_app "$probe"
"$probe/Contents/MacOS/MenuProbe"
"$app/Contents/MacOS/FolderChecks" --seed
"$app/Contents/MacOS/FolderChecks" 3>.build/light.png 4>.build/dark.png 5>.build/grid.png 6>.build/bookmarks.png 7>.build/list.png 8>.build/bookmarks-dark.png 9>.build/search-list.png 10>.build/search-grid.png 11>.build/menu.png 12>.build/general.png 13>.build/disks.png
