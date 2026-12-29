#!/bin/sh
# Builds the Mac app for release, signs it and installs it to /Applications.
#
# KEDULY_SIGN_IDENTITY names the signing identity. Without it the first valid one of the login
# keychain is used: a stable identity keeps the session readable in the Keychain from one version
# to the next, which an ad-hoc signature does not.
set -eu
cd "$(dirname "$0")/../macos"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "xcodegen is not installed" >&2
  exit 1
fi

identity=${KEDULY_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '$2 ~ /^[0-9A-F]+$/ { print $2; exit }')}
if [ -z "$identity" ]; then
  echo "no signing identity: the app is signed ad hoc and asks for the Keychain after each update" >&2
  identity=-
fi

target=${KEDULY_APPS_DIR:-/Applications}/Keduly.app
xcodegen generate --quiet
xcodebuild \
  -project Keduly.xcodeproj \
  -scheme Keduly \
  -configuration Release \
  -destination "generic/platform=macOS" \
  -derivedDataPath build \
  CODE_SIGN_IDENTITY=- \
  -quiet build

built=build/Build/Products/Release/Keduly.app
codesign --force --options runtime --sign "$identity" "$built"
codesign --verify --strict "$built"

osascript -e 'if application id "io.github.lewin671.keduly.mac" is running then tell application id "io.github.lewin671.keduly.mac" to quit' >/dev/null 2>&1 || true
while pgrep -f "^$target/" >/dev/null; do sleep 0.2; done
rm -rf "$target"
ditto "$built" "$target"
echo "installed $target"
