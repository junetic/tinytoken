#!/bin/bash
# Builds, signs and notarizes build/release/tinytoken.zip. Doesn't publish it.
# Needs a Developer ID Application certificate and a saved login:
#   xcrun notarytool store-credentials tinytoken --apple-id you@example.com --team-id TEAMID
set -euo pipefail
cd "$(dirname "$0")"
identity="${TINYTOKEN_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/"Developer ID Application:/ {print $2; exit}')}"
[ -n "$identity" ] || { echo "No Developer ID Application certificate found" >&2; exit 1; }
app=build/release/tinytoken.app
zip=build/release/tinytoken.zip
TINYTOKEN_APP="$app" TINYTOKEN_ARCHS="arm64 x86_64" TINYTOKEN_SIGN_IDENTITY="$identity" \
  TINYTOKEN_SIGN_FLAGS="--options runtime --timestamp" ./build.sh
ditto -c -k --keepParent "$app" "$zip"
xcrun notarytool submit "$zip" --keychain-profile "${TINYTOKEN_NOTARY_PROFILE:-tinytoken}" --wait
xcrun stapler staple "$app"
# Zip again so the download includes Apple's ticket.
ditto -c -k --keepParent "$app" "$zip"
spctl --assess --type execute --verbose "$app"
shasum -a 256 "$zip"
