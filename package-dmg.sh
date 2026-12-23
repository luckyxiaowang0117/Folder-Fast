#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source ./toolchain.sh
source ./signing.sh
select_development_identity
./build.sh
version="$(plutil -extract CFBundleShortVersionString raw QuickFolderBar/Info.plist)"
name="QuickFolderBar-$version-$(uname -m).dmg"
tmp="${TMPDIR:-/tmp}"
stage="$(mktemp -d "${tmp%/}/dmg.XXXXXX")"
mnt="$stage/mount"
mounted=false
cleanup() {
    if $mounted; then
        diskutil eject "$mnt" >/dev/null || return
    fi
    rm -rf "$stage"
}
trap cleanup EXIT
mkdir "$stage/payload"
ditto dist/QuickFolderBar.app "$stage/payload/QuickFolderBar.app"
ln -s /Applications "$stage/payload/Applications"
cp .build/AppIcon.icns "$stage/payload/.VolumeIcon.icns"
hdiutil create -fs APFS -size 64m -format UDRW -volname QuickFolderBar -srcfolder "$stage/payload" "$stage/source.dmg"
hdiutil attach -nobrowse -noautoopen -mountpoint "$mnt" "$stage/source.dmg"
mounted=true
if xcrun --find SetFile >/dev/null 2>&1; then
    xcrun SetFile -a C "$mnt"
    xcrun SetFile -a V "$mnt/.VolumeIcon.icns"
fi
diskutil eject "$mnt"
mounted=false
hdiutil convert "$stage/source.dmg" -format UDZO -imagekey zlib-level=9 -o "$stage/$name"
/usr/bin/codesign --force --sign "$CODE_SIGN_IDENTITY" --identifier local.quickfolderbar.QuickFolderBar.dmg "$stage/$name"
verify_development_signature "$stage/$name"
hdiutil verify "$stage/$name"
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mnt" "$stage/$name"
mounted=true
[[ "$(readlink "$mnt/Applications")" == /Applications ]]
[[ -s "$mnt/QuickFolderBar.app/Contents/Resources/AppIcon.icns" ]]
verify_development_signature "$mnt/QuickFolderBar.app"
verify_development_signature "$mnt/QuickFolderBar.app/Contents/PlugIns/QuickFolderBarFinder.appex"
ditto "$mnt/QuickFolderBar.app" "$stage/installed/QuickFolderBar.app"
verify_development_signature "$stage/installed/QuickFolderBar.app"
verify_development_signature "$stage/installed/QuickFolderBar.app/Contents/PlugIns/QuickFolderBarFinder.appex"
cmp "$stage/installed/QuickFolderBar.app/Contents/MacOS/QuickFolderBar" dist/QuickFolderBar.app/Contents/MacOS/QuickFolderBar
diskutil eject "$mnt"
mounted=false
mv -f "$stage/$name" "dist/$name"
verify_development_signature "dist/$name"
echo "安装镜像已验证 $PWD/dist/$name"
