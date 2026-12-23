#!/bin/bash
# Use only dedicated, uniquely named sample files on the requested mounted test volume.
set -euo pipefail
cd "$(dirname "$0")"
source ./toolchain.sh
ulimit -c 0
mkdir -p .build
swiftc -D VOLUME_PROBE -package-name folder_fast QuickFolderBar/Models/MenuKit.swift \
    QuickFolderBar/Services/MenuFiles.swift Checks/VolumeProbe.swift -o .build/VolumeProbe
.build/VolumeProbe "${1:-$PWD/.build}"
