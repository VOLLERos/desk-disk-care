#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

_env_sign_id="${SIGN_ID-}"
_env_team="${DEVELOPMENT_TEAM-}"
_env_prefix="${APP_ID_PREFIX-}"
_env_bundle_id="${BUNDLE_ID-}"
if [[ -f ./config.local.sh ]]; then
    # shellcheck source=/dev/null
    source ./config.local.sh
fi
SIGN_ID="${_env_sign_id:-${SIGN_ID:--}}"
DEVELOPMENT_TEAM="${_env_team:-${DEVELOPMENT_TEAM:-}}"
APP_ID_PREFIX="${_env_prefix:-${APP_ID_PREFIX:-dev.desk}}"
BUNDLE_ID="${_env_bundle_id:-${BUNDLE_ID:-${APP_ID_PREFIX}.disk-care}}"

app="磁盘管家.app"
mkdir -p .build "$app/Contents/MacOS" "$app/Contents/Resources"
patch --silent -o .build/LanguageFilesScanner.swift upstream/PureMac/LanguageFilesScanner.swift < patches/standalone-language.patch
patch --silent -o .build/DuplicateFinder.swift upstream/PureMac/DuplicateFinder.swift < patches/duplicate-enumerator.patch
xcrun swiftc -O -swift-version 5 -suppress-warnings -target "$(uname -m)-apple-macosx14.0" \
    Sources/*.swift .build/DuplicateFinder.swift \
    upstream/PureMac/{StorageExplorer,FileSize,ProviderPaths}.swift \
    .build/LanguageFilesScanner.swift -o .build/DiskCare

install -m 644 "assets/icon/disk-care.icns" "$app/Contents/Resources/DiskCare.icns"
install -m 755 .build/DiskCare "$app/Contents/MacOS/DiskCare"
install -m 644 Info.plist "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$app/Contents/Info.plist"
ditto zh-Hans.lproj "$app/Contents/Resources/zh-Hans.lproj"
install -m 644 upstream/PureMac/LICENSE "$app/Contents/Resources/PureMac-LICENSE"
install -m 644 LICENSE "$app/Contents/Resources/LICENSE.txt"
install -m 644 THIRD_PARTY_NOTICES.md "$app/Contents/Resources/THIRD_PARTY_NOTICES.md"

codesign --force --sign "$SIGN_ID" "$app"
codesign --verify --strict "$app"
echo "$PWD/$app"
