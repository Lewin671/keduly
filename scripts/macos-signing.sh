#!/bin/sh
# Puts what signing the Mac app needs on a GitHub runner: scripts/macos-signing.sh DIRECTORY
#
# MACOS_SIGNING is JSON: certificate (a base64 .p12 with the Developer ID Application key, its
# certificate and the intermediate one) and password. ASC_API_KEY is JSON: key (the .p8), key_id and
# issuer_id. The certificate goes into a keychain of its own in DIRECTORY, which joins the search list;
# the variables that scripts/package-macos.sh reads go to $GITHUB_ENV. Nothing secret is printed.
set -eu
dir=${1:?usage: scripts/macos-signing.sh DIRECTORY}
: "${MACOS_SIGNING:?}" "${ASC_API_KEY:?}" "${GITHUB_ENV:?}"
umask 077
mkdir -p "$dir"

keychain=$dir/signing.keychain-db
password=$(openssl rand -hex 24)
printf '%s' "$MACOS_SIGNING" | jq -er .certificate | base64 --decode > "$dir/signing.p12"
security create-keychain -p "$password" "$keychain"
security set-keychain-settings "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$dir/signing.p12" -k "$keychain" -T /usr/bin/codesign \
  -P "$(printf '%s' "$MACOS_SIGNING" | jq -er .password)" >/dev/null
rm "$dir/signing.p12"
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" >/dev/null
existing=$(security list-keychains -d user | tr -d '"' | xargs)
# shellcheck disable=SC2086 # keychain paths without spaces, one word each
security list-keychains -d user -s "$keychain" $existing

printf '%s' "$ASC_API_KEY" | jq -er .key > "$dir/notary.p8"
{
  echo "KEDULY_NOTARY_KEY=$dir/notary.p8"
  echo "KEDULY_NOTARY_KEY_ID=$(printf '%s' "$ASC_API_KEY" | jq -er .key_id)"
  echo "KEDULY_NOTARY_ISSUER=$(printf '%s' "$ASC_API_KEY" | jq -er .issuer_id)"
} >> "$GITHUB_ENV"
