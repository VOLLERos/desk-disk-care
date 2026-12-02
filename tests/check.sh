#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
./build.sh
fixture=$(python3 tests/fixture.py)
xcrun swiftc -O -swift-version 5 -suppress-warnings tests/Verify.swift Sources/{Scan,Recovery,Login}.swift .build/DuplicateFinder.swift upstream/PureMac/{StorageExplorer,FileSize,ProviderPaths}.swift .build/LanguageFilesScanner.swift -o .build/verify
.build/verify "$fixture"
