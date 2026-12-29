#!/bin/sh
# Builds the Mac app and runs its unit tests, and checks that every string it names exists.
# Needs Xcode and XcodeGen (https://github.com/yonaskolb/XcodeGen).
set -eu
cd "$(dirname "$0")/../macos"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "xcodegen is not installed" >&2
  exit 1
fi

# M("key") reads Mac.strings and L("key") the shared file; a missing key would show as itself.
missing=$(
  for pair in 'M Keduly/Resources/zh-Hans.lproj/Mac.strings' 'L ../apple/Resources/zh-Hans.lproj/Localizable.strings'; do
    fn=${pair%% *} file=${pair#* }
    grep -rhoE "\b$fn\(\"[A-Za-z0-9_.]+\"[,)]" Keduly ../apple --include='*.swift' | sed -E 's/.*"(.*)".*/\1/' | sort -u |
      while read -r key; do grep -qF "\"$key\" =" "$file" || echo "$fn(\"$key\")"; done
  done
)
if [ -n "$missing" ]; then
  echo "strings without a text:" >&2
  echo "$missing" >&2
  exit 1
fi

xcodegen generate --quiet
xcodebuild \
  -project Keduly.xcodeproj \
  -scheme Keduly \
  -destination "platform=macOS,arch=$(uname -m)" \
  -derivedDataPath build \
  CODE_SIGN_IDENTITY=- \
  test

echo "Mac checks passed"
