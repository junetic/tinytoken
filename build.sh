#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=14.0
app=build/tinytoken.app
core="Quota.swift Snapshot.swift Login.swift Claude.swift Codex.swift Logos.swift Alerts.swift"
mkdir -p "$app/Contents/MacOS"
xcrun swiftc -swift-version 5 $core Tests.swift -o build/tests
build/tests
xcrun swiftc -swift-version 5 -O $core Client.swift tinytoken.swift -o "$app/Contents/MacOS/tinytoken"
xcrun swiftc -swift-version 5 -O Quota.swift Snapshot.swift Capture.swift -o "$app/Contents/MacOS/tinytoken-status"
cp Info.plist "$app/Contents/"
plutil -lint "$app/Contents/Info.plist"
# macOS ties Keychain approval to the signature. A certificate keeps it across rebuilds; ad-hoc (-) doesn't.
# Set TINYTOKEN_SIGN_IDENTITY to choose a certificate, or to - for ad-hoc.
identity="${TINYTOKEN_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk '/"Apple Development:/ {print $2; exit}')}"
identity="${identity:--}"
codesign --force --sign "$identity" "$app/Contents/MacOS/tinytoken-status"
codesign --force --sign "$identity" "$app"
codesign --verify --deep --strict "$app"
echo "Built $app"
