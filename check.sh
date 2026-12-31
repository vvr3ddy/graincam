#!/bin/bash
set -euo pipefail
bash build.sh
xcrun simctl install booted .build/Build/Products/Debug-iphonesimulator/Grain.app
xcrun simctl launch --terminate-running-process --console booted "$(plutil -extract CFBundleIdentifier raw .build/Build/Products/Debug-iphonesimulator/Grain.app/Info.plist)" --render-checks 2>&1 | tee /tmp/grain-checks.log
grep -q GRAIN_CHECKS_PASS /tmp/grain-checks.log
xcrun simctl launch --terminate-running-process --console booted "$(plutil -extract CFBundleIdentifier raw .build/Build/Products/Debug-iphonesimulator/Grain.app/Info.plist)" --finder-check 2>&1 | tee /tmp/grain-layout.log
grep -q GRAIN_LAYOUT_PASS /tmp/grain-layout.log
