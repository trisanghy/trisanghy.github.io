#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
APP="$PWD/dist/Open Media Player.app"
"$APP/Contents/MacOS/OpenMediaPlayer" >dist/launch.log 2>&1 &
PID=$!
trap 'kill "$PID" 2>/dev/null || true' EXIT
cat >dist/Window.swift <<'SWIFT'
import AppKit
import CoreGraphics
let pid = pid_t(CommandLine.arguments[1])!
if let app=NSRunningApplication(processIdentifier:pid){ _=app.activate(options:[.activateAllWindows]) }
let windows=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
for w in windows {
 guard (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
 let bounds=w[kCGWindowBounds as String] as? [String:Any],
 (bounds["Width"] as? NSNumber)?.intValue ?? 0 >= 800,
 (bounds["Height"] as? NSNumber)?.intValue ?? 0 >= 500,
 let id=w[kCGWindowNumber as String] as? NSNumber else {continue}
 print(id);exit(0)
}
exit(1)
SWIFT
xcrun swiftc dist/Window.swift -o dist/window
for i in $(seq 1 25); do
 if ID=$(dist/window "$PID"); then
   sleep 2
   screencapture -x -l "$ID" dist/home-real.png
   test -s dist/home-real.png
   sips -g pixelWidth -g pixelHeight dist/home-real.png
   exit 0
 fi
 kill -0 "$PID"
 sleep 1
done
exit 1
