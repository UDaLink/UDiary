#!/usr/bin/env bash
# Run the end-to-end smoke test. Attachments land in the result bundle.
# Usage: scripts/ios-ui-test.sh [device-name] [result-path]
set -euo pipefail
cd "$(dirname "$0")/../apps/apple"

DEVICE="${1:-iPhone 17}"
RESULT="${2:-../.shots/ui.xcresult}"

xcodegen generate
rm -rf "$RESULT"
xcodebuild test -project UDiary.xcodeproj -scheme UDiary \
  -destination "platform=iOS Simulator,name=$DEVICE" \
  -resultBundlePath "$RESULT" CODE_SIGNING_ALLOWED=NO
