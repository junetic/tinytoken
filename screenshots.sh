#!/bin/bash
# Regenerates assets/screenshot-{light,dark}.png and assets/menubar-{light,dark}.png from the built app's demo data.
# Needs screen recording permission for your terminal. Run ./build.sh first.
set -euo pipefail
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
xcrun swiftc -O tools/window-id.swift -o "$work/window-id"

for look in light dark; do
  for tab in usage recent; do
    open -n build/tinytoken.app --args -screenshot "$tab" -appearance "$look"
    sleep 3
    pid=$(pgrep -nf "tinytoken -screenshot $tab -appearance $look")
    screencapture -o -x -l"$("$work/window-id" "$pid")" "$work/$tab.png"
    kill "$pid"
  done
  swift tools/combine-screenshots.swift "$work/usage.png" "$work/recent.png" "assets/screenshot-$look.png"
  open -n build/tinytoken.app --args -screenshot menubar -appearance "$look"
  sleep 3
  pid=$(pgrep -nf "tinytoken -screenshot menubar -appearance $look")
  screencapture -o -x -l"$("$work/window-id" "$pid")" "assets/menubar-$look.png"
  kill "$pid"
done
echo "Updated the screenshot and menubar images in assets"
