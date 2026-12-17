#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=14.0
app=build/tinytoken.app
core="Sources/Quota.swift Sources/Snapshot.swift Sources/Login.swift Sources/Claude.swift Sources/Codex.swift Sources/Logos.swift Sources/Alerts.swift"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
xcrun swiftc -swift-version 5 $core Tests/Tests.swift -o build/tests
build/tests
xcrun swiftc -swift-version 5 -O $core Sources/Providers.swift Sources/tinytoken.swift -o "$app/Contents/MacOS/tinytoken"
xcrun swiftc -swift-version 5 -O Sources/Quota.swift Sources/Snapshot.swift Sources/StatusHelper.swift -o "$app/Contents/MacOS/tinytoken-status"
cp Sources/Info.plist "$app/Contents/"
cp assets/AppIcon.icns "$app/Contents/Resources/"
plutil -lint "$app/Contents/Info.plist"
# macOS ties Keychain approval to the signature. A certificate keeps it across rebuilds; ad-hoc (-) doesn't.
# Set TINYTOKEN_SIGN_IDENTITY to choose a certificate, or to - for ad-hoc.
identity="${TINYTOKEN_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk '/"Apple Development:/ {print $2; exit}')}"
identity="${identity:--}"
codesign --force --sign "$identity" "$app/Contents/MacOS/tinytoken-status"
codesign --force --sign "$identity" "$app"
codesign --verify --deep --strict "$app"
# Finder caches icons until the bundle's date changes.
touch "$app"
echo "Built $app"
