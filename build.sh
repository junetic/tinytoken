#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="${TINYTOKEN_APP:-build/tinytoken.app}"
archs="${TINYTOKEN_ARCHS:-$(uname -m)}"
core="Sources/Quota.swift Sources/Snapshot.swift Sources/Login.swift Sources/Claude.swift Sources/Codex.swift Sources/Logos.swift Sources/Alerts.swift Sources/Providers.swift Sources/History.swift Sources/Shortcuts.swift Sources/Updates.swift"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"

MACOSX_DEPLOYMENT_TARGET=14.0 xcrun swiftc -swift-version 5 $core Tests/HistoryTests.swift Tests/ShortcutTests.swift Tests/UpdateTests.swift Tests/Tests.swift -o build/tests
build/tests

pids=()
for arch in $archs; do
  xcrun swiftc -swift-version 5 -O -target "$arch-apple-macos14.0" $core Sources/Context.swift Sources/tinytoken.swift -o "$work/tinytoken-$arch" &
  pids+=($!)
  xcrun swiftc -swift-version 5 -O -target "$arch-apple-macos14.0" Sources/Quota.swift Sources/Snapshot.swift Sources/StatusHelper.swift -o "$work/tinytoken-status-$arch" &
  pids+=($!)
done
for pid in "${pids[@]}"; do wait "$pid"; done
for name in tinytoken tinytoken-status; do
  slices=()
  for arch in $archs; do slices+=("$work/$name-$arch"); done
  lipo -create "${slices[@]}" -output "$app/Contents/MacOS/$name"
done

cp Sources/Info.plist "$app/Contents/"
cp assets/AppIcon.icns "$app/Contents/Resources/"
plutil -lint "$app/Contents/Info.plist"

# macOS ties Keychain approval to the signature. A certificate keeps it across rebuilds; ad-hoc (-) doesn't.
# Set TINYTOKEN_SIGN_IDENTITY to choose a certificate, or to - for ad-hoc.
identity="${TINYTOKEN_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk '/"Apple Development:/ {print $2; exit}')}"
identity="${identity:--}"
codesign --force ${TINYTOKEN_SIGN_FLAGS:-} --sign "$identity" "$app/Contents/MacOS/tinytoken-status"
codesign --force ${TINYTOKEN_SIGN_FLAGS:-} --sign "$identity" "$app"
codesign --verify --deep --strict "$app"
# Finder caches icons until the bundle's date changes.
touch "$app"
echo "Built $app"
