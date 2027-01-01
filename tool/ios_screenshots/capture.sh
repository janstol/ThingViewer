#!/usr/bin/env bash
# Captures the App Store screenshots into docs/screenshots/ios on two simulators. Needs ImageMagick. SKIP_BUILD=1 reuses the last build.
set -euo pipefail
cd "$(dirname "$0")/../.."

bundle=dev.stol.thingviewer.screenshots
app=build/ios_screenshots/Runner.app
if [[ -z "${SKIP_BUILD:-}" ]]; then
  flutter build ios --simulator --debug -t tool/ios_screenshots/main.dart
  # iPadOS can show the app name in the status bar. Use the production one, and a separate identifier so that ThingViewer Dev and its data stay as they are.
  rm -rf build/ios_screenshots
  mkdir -p build/ios_screenshots
  cp -R build/ios/iphonesimulator/Runner.app "$app"
  plutil -replace CFBundleDisplayName -string ThingViewer "$app/Info.plist"
  plutil -replace CFBundleIdentifier -string "$bundle" "$app/Info.plist"
  # simctl cannot rotate a simulator, but iPadOS turns the screen for an app that only supports landscape.
  plutil -replace "UISupportedInterfaceOrientations~ipad" -json '["UIInterfaceOrientationLandscapeRight"]' "$app/Info.plist"
  plutil -replace UIRequiresFullScreen -bool YES "$app/Info.plist"
  codesign --force --sign - "$app"
fi

capture() {
  local folder="docs/screenshots/ios/$1" device="$2" size="$3" turn="$4" raw request name scene theme
  shift 4
  mkdir -p "$folder"
  raw="$(mktemp -d)"
  xcrun simctl bootstatus "$device" -b >/dev/null
  xcrun simctl install "$device" "$app"
  request="$(xcrun simctl get_app_container "$device" "$bundle" data)/tmp/shot"
  for shot in "$@"; do
    read -r name scene theme <<<"$shot"
    # The real time, so that it matches the readings.
    xcrun simctl status_bar "$device" override --time "$(date +%H:%M)" --batteryState discharging --batteryLevel 100 --wifiBars 3 --cellularMode active --cellularBars 4 --operatorName ''
    echo "$scene $theme" >"$request"
    xcrun simctl launch --terminate-running-process "$device" "$bundle" >/dev/null
    # The app deletes the request once the scene is on screen.
    for _ in $(seq 60); do
      [[ -e "$request" ]] || break
      sleep 0.5
    done
    [[ ! -e "$request" ]] || {
      echo "Timed out: $folder/$name" >&2
      exit 1
    }
    xcrun simctl io "$device" screenshot --type=png "$raw/shot.png" >/dev/null 2>&1
    # A landscape screen is saved as portrait pixels. App Store Connect rejects an alpha channel.
    magick "$raw/shot.png" -rotate "$turn" +repage -background black -alpha remove -alpha off -strip "PNG24:$folder/$name.png"
    [[ "$(magick identify -format '%wx%h %[channels]' "$folder/$name.png")" == "$size srgb"* ]] || {
      echo "Unexpected size or format: $folder/$name.png" >&2
      exit 1
    }
  done
  xcrun simctl uninstall "$device" "$bundle"
  xcrun simctl status_bar "$device" clear
  rm -r "$raw"
}

capture iphone "${IPHONE_SIM:-iPhone 18 Pro}" 1206x2622 0 \
  '01_list list light' '02_chart chart light' '03_detail detail light' \
  '04_week week dark' '05_table table light' '06_list_dark list dark' &
iphone=$!
capture ipad "${IPAD_SIM:-iPad Pro 13-inch (M5)}" 2752x2064 -90 \
  '01_split detail light' '02_chart chart light' '03_split_dark detail dark' \
  '04_week week dark' '05_table table light' &
ipad=$!
wait "$iphone"
wait "$ipad"
echo "Saved to docs/screenshots/ios. Look at every image before uploading it."
