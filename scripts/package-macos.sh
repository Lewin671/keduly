#!/bin/sh
# Builds the disk image of the Mac app that a release offers: scripts/package-macos.sh OUTPUT.dmg
#
# With KEDULY_NOTARY_KEY (path of an App Store Connect API key, .p8), KEDULY_NOTARY_KEY_ID and
# KEDULY_NOTARY_ISSUER set, the app and the image are signed with the Developer ID in the keychain and
# notarized by Apple, so that macOS opens them without objection. Without them the app is signed ad hoc,
# which only shows that it builds.
set -eu
out=${1:?usage: scripts/package-macos.sh OUTPUT.dmg}
root=$(cd "$(dirname "$0")/.." && pwd)
app=$root/macos/build/Build/Products/Release/Keduly.app

identity=-
if [ -n "${KEDULY_NOTARY_KEY:-}" ]; then
  : "${KEDULY_NOTARY_KEY_ID:?}" "${KEDULY_NOTARY_ISSUER:?}"
  identity=$(security find-identity -v -p codesigning | awk '/"Developer ID Application:/ { print $2; exit }')
  if [ -z "$identity" ]; then
    echo "no Developer ID Application identity in the keychain" >&2
    exit 1
  fi
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# notarize UPLOAD TARGET: has Apple notarize UPLOAD, then attaches the ticket to TARGET, which makes it
# open on a Mac that is offline too.
notarize() {
  xcrun notarytool submit "$1" --key "$KEDULY_NOTARY_KEY" --key-id "$KEDULY_NOTARY_KEY_ID" \
    --issuer "$KEDULY_NOTARY_ISSUER" --wait --timeout 20m > "$work/notary.txt" || true
  if ! grep -q '^ *status: Accepted$' "$work/notary.txt"; then
    cat "$work/notary.txt" >&2
    echo "Apple did not notarize $(basename "$2")" >&2
    exit 1
  fi
  xcrun stapler staple -q "$2"
  xcrun stapler validate -q "$2"
}

"$root/scripts/build-macos.sh" "$identity"
if [ "$identity" != - ]; then
  ditto -c -k --keepParent "$app" "$work/Keduly.zip"
  notarize "$work/Keduly.zip" "$app"
fi

stage=$work/image
mkdir "$stage"
ditto "$app" "$stage/Keduly.app"
ln -s /Applications "$stage/Applications"
mkdir -p "$(dirname "$out")"
hdiutil create -quiet -volname Keduly -srcfolder "$stage" -fs HFS+ -format UDZO -ov "$out"
if [ "$identity" != - ]; then
  codesign --sign "$identity" --timestamp "$out"
  notarize "$out" "$out"
fi
hdiutil verify -quiet "$out"
echo "wrote $out"
