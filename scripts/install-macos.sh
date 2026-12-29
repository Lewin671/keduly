#!/bin/sh
# Builds the Mac app for release, signs it and installs it to /Applications.
#
# KEDULY_SIGN_IDENTITY names the signing identity. Without it a Developer ID in the keychain is used,
# as for a release, or else the first valid identity: a stable one keeps the session readable in the
# Keychain from one version to the next, which an ad-hoc signature does not.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)

identity=${KEDULY_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '
  /"Developer ID Application:/ { id = $2; exit }
  !id && $2 ~ /^[0-9A-F]+$/ { id = $2 }
  END { print id }')}
if [ -z "$identity" ]; then
  echo "no signing identity: the app is signed ad hoc and asks for the Keychain after each update" >&2
  identity=-
fi

"$root/scripts/build-macos.sh" "$identity"
built=$root/macos/build/Build/Products/Release/Keduly.app
target=${KEDULY_APPS_DIR:-/Applications}/Keduly.app

osascript -e 'if application id "io.github.lewin671.keduly.mac" is running then tell application id "io.github.lewin671.keduly.mac" to quit' >/dev/null 2>&1 || true
while pgrep -f "^$target/" >/dev/null; do sleep 0.2; done
rm -rf "$target"
ditto "$built" "$target"
echo "installed $target"
