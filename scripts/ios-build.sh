#!/usr/bin/env bash
# Generate the Xcode project and build for the simulator.
# Usage: scripts/ios-build.sh [device-name]
set -euo pipefail
cd "$(dirname "$0")/../apps/apple"

command -v xcodegen >/dev/null || { echo "xcodegen not found: brew install xcodegen"; exit 1; }
DEVICE="${1:-iPhone 17}"

xcodegen generate
xcodebuild -project UDiary.xcodeproj -scheme UDiary \
  -destination "platform=iOS Simulator,name=$DEVICE" \
  -configuration Debug CODE_SIGNING_ALLOWED=NO build
