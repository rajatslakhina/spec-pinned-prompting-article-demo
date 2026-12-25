#!/bin/bash
# Builds Demo.xcodeproj, boots a new simulator just for this run, launches each
# screen, checks the app is still running, saves a screenshot, then deletes the
# simulator. Usage: Scripts/capture-screenshots.sh [output-dir]
set -euo pipefail
cd "$(dirname "$0")/.."
out=${1:-Demo/Screenshots}
mkdir -p "$out"
out=$(cd "$out" && pwd)
runtime=$(xcrun simctl list runtimes | awk '/iOS 27.3/ {print $NF}' | tail -1)
[ -n "$runtime" ] || { echo "no iOS 27.3 runtime" >&2; exit 1; }
udid=$(xcrun simctl create "SpecPin-capture-$$" "iPhone 17 Pro" "$runtime")
cleanup() { xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true; xcrun simctl delete "$udid" >/dev/null 2>&1 || true; }
trap cleanup EXIT
echo "commit: $(git rev-parse --short HEAD)"
echo "simulator: $udid (iPhone 17 Pro, $runtime)"
mkdir -p build
xcodebuild -project Demo.xcodeproj -scheme Demo -configuration Debug \
  -destination "id=$udid" -derivedDataPath build CODE_SIGNING_ALLOWED=NO build > build/xcodebuild.log 2>&1 \
  || { tail -30 build/xcodebuild.log; exit 1; }
echo "build: succeeded"
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" -b > /dev/null
app=build/Build/Products/Debug-iphonesimulator/Demo.app
xcrun simctl install "$udid" "$app"
xcrun simctl status_bar "$udid" override --time "9:41" --batteryState charged --batteryLevel 100 || true
for screen in runs trap; do
  xcrun simctl terminate "$udid" com.rajatslakhina.specpin.demo > /dev/null 2>&1 || true
  pid=$(xcrun simctl launch "$udid" com.rajatslakhina.specpin.demo -screen "$screen" | awk '{print $NF}')
  sleep 6
  services=$(xcrun simctl spawn "$udid" launchctl list)
  if ! grep -q "com.rajatslakhina.specpin.demo" <<< "$services"; then
    echo "screen $screen: app not running after launch (pid $pid)" >&2; exit 1
  fi
  xcrun simctl io "$udid" screenshot "$out/$screen.png" > /dev/null 2>&1
  echo "screen $screen: running (pid $pid), saved $out/$screen.png md5 $(md5 -q "$out/$screen.png")"
done
sips -c 2320 1179 --cropOffset 150 0 "$out/runs.png" --out "$out/runs-pinned.png" > /dev/null
echo "saved $out/runs-pinned.png (runs.png without the status bar, pinned rows only) md5 $(md5 -q "$out/runs-pinned.png")"
echo "simulator deleted on exit"
