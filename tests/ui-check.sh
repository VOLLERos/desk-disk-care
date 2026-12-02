#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if pgrep -x DiskCare >/dev/null; then
    echo '请先退出已打开的磁盘管家，以便验收使用独立样本。'
    exit 1
fi
./build.sh
fixture=$(python3 tests/fixture.py --ui)
xcrun swiftc tests/RunningSample.swift -o "$fixture/Applications/HarborSample.app/Contents/MacOS/HarborSample"
xcrun swiftc tests/ui-check.swift -o .build/ui-check
xcrun swiftc -parse-as-library tests/window.swift -o .build/capture
bundle_id=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "磁盘管家.app/Contents/Info.plist")
export BUNDLE_ID="$bundle_id"
cleanup() {
    if [[ -n "${app_pid:-}" ]]; then kill "$app_pid" 2>/dev/null || true; fi
}
trap cleanup EXIT
"磁盘管家.app/Contents/MacOS/DiskCare" --fixture "$fixture" &
app_pid=$!
sleep 1
if [[ "${CAPTURE_UI:-0}" != 0 ]]; then
    .build/ui-check "$fixture" "$PWD/.build/capture"
else
    .build/ui-check "$fixture"
fi
