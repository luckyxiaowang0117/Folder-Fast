# Shared by the release, image and self-check scripts. Use the certificate
# fingerprint throughout each build so all artifacts have the same signer.
select_development_identity() {
    local identities matches
    identities="$(/usr/bin/security find-identity -v -p codesigning)" || return 1
    matches="$(printf '%s\n' "$identities" | awk '
        $1 ~ /^[0-9]+[)]$/ && length($2) == 40 && $2 ~ /^[[:xdigit:]]+$/ {
            name = $0
            sub(/^[^"]*"/, "", name)
            sub(/".*$/, "", name)
            if (name !~ /^Apple Development: /) next
            requested = ENVIRON["CODE_SIGN_IDENTITY"]
            fingerprint = toupper($2)
            if (requested != "" && requested != "Apple Development" &&
                requested != name && toupper(requested) != fingerprint) next
            if (!found[fingerprint]++) print fingerprint
        }')" || return 1

    if [[ -z "$matches" ]]; then
        echo "找不到匹配的有效 Apple Development 签名身份，请检查钥匙串和 CODE_SIGN_IDENTITY。" >&2
        return 1
    fi
    if [[ "$matches" == *$'\n'* ]]; then
        echo "存在多个有效的 Apple Development 身份，请通过 CODE_SIGN_IDENTITY 指定证书指纹。" >&2
        echo "可用 security find-identity -v -p codesigning 查看指纹。" >&2
        return 1
    fi
    export CODE_SIGN_IDENTITY="$matches"
}

verify_development_signature() {
    /usr/bin/codesign --verify --strict --verbose=2 \
        -R="anchor apple generic and certificate leaf = H\"${CODE_SIGN_IDENTITY}\"" "$1"
}

sign_development_app() {
    /usr/bin/codesign --force --sign "$CODE_SIGN_IDENTITY" \
        --entitlements "${entitlements:-QuickFolderBar/QuickFolderBar.entitlements}" "$1" || return 1
    verify_development_signature "$1"
}

# Derive the macOS group prefix from the actual selected signer, including on a clean checkout.
prepare_menu_group() {
    local stage="$1" app="$2" suffix="$3" team
    cp "$app/Contents/MacOS/$(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist")" "$stage/probe"
    /usr/bin/codesign --force --sign "$CODE_SIGN_IDENTITY" "$stage/probe"
    team="$(/usr/bin/codesign -dv "$stage/probe" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
    [[ "$team" =~ ^[A-Z0-9]{10}$ ]] || { echo "无法确认签名团队" >&2; return 1; }
    group="$team.local.quickfolderbar.$suffix"
    plutil -insert QFBGroup -string "$group" "$app/Contents/Info.plist"
    entitlements="$stage/group.entitlements"
    cp QuickFolderBar/QuickFolderBar.entitlements "$entitlements"
    /usr/libexec/PlistBuddy -c "Add :com.apple.security.application-groups array" \
        -c "Add :com.apple.security.application-groups:0 string $group" "$entitlements"
    ditto Assets/Templates "$app/Contents/Resources/Templates"
}

embed_menu_extension() {
    local app="$1" ext="$1/Contents/PlugIns/QuickFolderBarFinder.appex" plist
    mkdir -p "$ext/Contents/MacOS"
    plist="$ext/Contents/Info.plist"
    cp "$app/Contents/Info.plist" "$plist"
    plutil -remove CFBundleURLTypes "$plist"
    plutil -remove LSUIElement "$plist"
    plutil -remove CFBundleIconFile "$plist"
    plutil -replace CFBundleIdentifier -string local.quickfolderbar.QuickFolderBar.Finder "$plist"
    plutil -replace CFBundleExecutable -string QuickFolderBarFinder "$plist"
    plutil -replace CFBundleName -string QuickFolderBarFinder "$plist"
    plutil -replace CFBundleDisplayName -string "QuickFolderBar 访达菜单" "$plist"
    plutil -replace CFBundlePackageType -string XPC! "$plist"
    plutil -insert NSExtension -json '{"NSExtensionPointIdentifier":"com.apple.FinderSync","NSExtensionPrincipalClass":"QuickFolderBarFinder"}' "$plist"
    install -m 755 .build/QuickFolderBarFinder "$ext/Contents/MacOS/"
    sign_development_app "$ext"
}
