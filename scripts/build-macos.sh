#!/bin/sh
# Builds the Mac app for release and signs it: scripts/build-macos.sh [IDENTITY]
# IDENTITY is a code signing identity; without one the signature is ad hoc.
# The app is left at macos/build/Build/Products/Release/Keduly.app, for both Mac architectures.
# Needs Xcode and XcodeGen (https://github.com/yonaskolb/XcodeGen).
set -eu
cd "$(dirname "$0")/../macos"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "xcodegen is not installed" >&2
  exit 1
fi

xcodegen generate --quiet
xcodebuild \
  -project Keduly.xcodeproj \
  -scheme Keduly \
  -configuration Release \
  -destination "generic/platform=macOS" \
  -derivedDataPath build \
  CODE_SIGN_IDENTITY=- \
  -quiet build

app=build/Build/Products/Release/Keduly.app
identity=${1:--}
# Apple only notarizes a signature that carries its time; an ad-hoc one cannot.
timestamp=--timestamp
[ "$identity" != - ] || timestamp=--timestamp=none
codesign --force --options runtime "$timestamp" --sign "$identity" "$app"
codesign --verify --strict "$app"
