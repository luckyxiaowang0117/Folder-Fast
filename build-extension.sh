#!/bin/bash
set -euo pipefail
source ./toolchain.sh
swiftc -strict-concurrency=complete -warnings-as-errors -O -parse-as-library -module-name QuickFolderBarFinder -package-name folder_fast \
    -target "$(uname -m)-apple-macos13.0" -application-extension -Xlinker -e -Xlinker _NSExtensionMain \
    QuickFolderBar/Models/MenuKit.swift FinderExtension/FinderSync.swift -o .build/QuickFolderBarFinder
