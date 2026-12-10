#!/usr/bin/env bash
# Build, notarize and publish a Montr release that Sparkle can install.
#
# Usage: script/release.sh <version> <build-number>
#   e.g. script/release.sh 1.1.0 2
#
# Needs (see docs/RELEASING.md):
#   - a "Developer ID Application" certificate in the login keychain
#   - a notarytool keychain profile (NOTARY_PROFILE, default "montr-notary")
#   - the Sparkle EdDSA private key in the login keychain (generate_keys)
#   - gh, authenticated for this repo
set -euo pipefail

VERSION="${1:?usage: script/release.sh <version> <build-number>}"
BUILD="${2:?usage: script/release.sh <version> <build-number>}"
NOTARY_PROFILE="${NOTARY_PROFILE:-montr-notary}"
REPO="iamngoni/Montr-Control-Your-Displays"
TAG="v${VERSION}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT="${ROOT_DIR}/Montr — Control Your Displays.xcodeproj"
SCHEME="Montr — Control Your Displays"
APP_NAME="Montr — Control Your Displays"
WORK="${ROOT_DIR}/build/release-${VERSION}"
DERIVED="${ROOT_DIR}/build/DerivedData"
ARCHIVE="${WORK}/Montr.xcarchive"
EXPORT="${WORK}/export"
UPDATES="${WORK}/updates"
ZIP_NAME="Montr-${VERSION}.zip"

rm -rf "${WORK}"
mkdir -p "${EXPORT}" "${UPDATES}"

echo "==> Archiving ${VERSION} (${BUILD})"
xcodebuild archive \
  -project "${PROJECT}" \
  -scheme "${SCHEME}" \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath "${DERIVED}" \
  -archivePath "${ARCHIVE}" \
  MARKETING_VERSION="${VERSION}" \
  CURRENT_PROJECT_VERSION="${BUILD}"

cat > "${WORK}/ExportOptions.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>developer-id</string>
    <key>signingStyle</key>
    <string>automatic</string>
</dict>
</plist>
PLIST

echo "==> Exporting with Developer ID"
xcodebuild -exportArchive \
  -archivePath "${ARCHIVE}" \
  -exportPath "${EXPORT}" \
  -exportOptionsPlist "${WORK}/ExportOptions.plist"

APP="${EXPORT}/${APP_NAME}.app"
SUBMIT_ZIP="${WORK}/notarize.zip"

echo "==> Notarizing"
/usr/bin/ditto -c -k --keepParent "${APP}" "${SUBMIT_ZIP}"
xcrun notarytool submit "${SUBMIT_ZIP}" --keychain-profile "${NOTARY_PROFILE}" --wait
xcrun stapler staple "${APP}"

echo "==> Packaging"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "${APP}" "${UPDATES}/${ZIP_NAME}"

SPARKLE_BIN="$(find "${DERIVED}/SourcePackages/artifacts" -type d -path '*Sparkle/bin' | head -1)"
if [[ -z "${SPARKLE_BIN}" ]]; then
  echo "Sparkle tools not found under ${DERIVED}/SourcePackages/artifacts" >&2
  exit 1
fi

# Keep earlier releases in the feed: start from the published appcast if there is one.
gh release download --repo "${REPO}" --pattern appcast.xml --dir "${UPDATES}" 2>/dev/null || true

echo "==> Generating appcast"
"${SPARKLE_BIN}/generate_appcast" \
  --download-url-prefix "https://github.com/${REPO}/releases/download/${TAG}/" \
  --link "https://github.com/${REPO}" \
  "${UPDATES}"

echo "==> Publishing ${TAG}"
gh release create "${TAG}" \
  --repo "${REPO}" \
  --title "Montr ${VERSION}" \
  --generate-notes \
  "${UPDATES}/${ZIP_NAME}" \
  "${UPDATES}/appcast.xml"

echo "Done: https://github.com/${REPO}/releases/tag/${TAG}"
