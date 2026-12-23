# Use the standalone Command Line Tools if the selected Xcode is not ready.
# Never change the system-wide xcode-select setting.
if [[ -z "${DEVELOPER_DIR:-}" && -x /Library/Developer/CommandLineTools/usr/bin/swift ]] &&
    ! swift --version >/dev/null 2>&1; then
    export DEVELOPER_DIR=/Library/Developer/CommandLineTools
fi
