#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../apps/apple/Packages/UDiaryCore"
swift test "$@"
