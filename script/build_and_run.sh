#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DERIVED_DATA="${HOME}/Library/Developer/Xcode/DerivedData/Montr"
APP_NAME="Montr — Control Your Displays"
APP_PATH="${DERIVED_DATA}/Build/Products/Release/${APP_NAME}.app"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}"

cd "${ROOT_DIR}"

pkill -f "${APP_NAME}.app/Contents/MacOS/${APP_NAME}" 2>/dev/null || true

xcodebuild \
  -project "Montr — Control Your Displays.xcodeproj" \
  -scheme "Montr — Control Your Displays" \
  -configuration Release \
  -destination 'platform=macOS' \
  -derivedDataPath "${DERIVED_DATA}" \
  build

/usr/bin/open -n "${APP_PATH}"

if [[ "${1:-}" == "--verify" ]]; then
  sleep 2
  pgrep -f "${APP_NAME}.app/Contents/MacOS/${APP_NAME}" >/dev/null
fi
