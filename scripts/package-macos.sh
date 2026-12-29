#!/bin/sh
# Builds the disk image of the Mac app that a release offers: scripts/package-macos.sh OUTPUT.dmg
# The app is signed ad hoc, not by a registered developer, so macOS asks before it first opens.
set -eu
out=${1:?usage: scripts/package-macos.sh OUTPUT.dmg}
root=$(cd "$(dirname "$0")/.." && pwd)

"$root/scripts/build-macos.sh"

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
chmod 755 "$stage"
ditto "$root/macos/build/Build/Products/Release/Keduly.app" "$stage/Keduly.app"
ln -s /Applications "$stage/Applications"
mkdir -p "$(dirname "$out")"
hdiutil create -quiet -volname Keduly -srcfolder "$stage" -fs HFS+ -format UDZO -ov "$out"
hdiutil verify -quiet "$out"
echo "wrote $out"
