#!/bin/bash
set -o pipefail
xcodebuild -project Grain.xcodeproj -scheme Grain -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath .build CODE_SIGNING_ALLOWED=NO build 2>&1 | tee /tmp/grain-build.log | grep -E 'error:|warning:|BUILD '
