#!/bin/bash
set -euo pipefail

device=$(flutter devices --machine | /usr/bin/ruby -rjson -e '
  devices = JSON.parse(STDIN.read).select do |d|
    d["targetPlatform"] == "ios" && d["isSupported"] && !d["emulator"]
  end
  requested = ENV["IOS_DEVICE"].to_s
  devices.select! { |d| d["id"] == requested } unless requested.empty?
  unless devices.one?
    abort "Expected one available physical iPhone or iPad. Run flutter devices and set IOS_DEVICE to the device ID."
  end
  puts devices.first.fetch("id")
')

case "$1" in
  debug)
    # Flutter 3.50 can stall while attaching LLDB directly on iOS 27. Let Xcode attach instead.
    export FLUTTER_LLDB_DEBUGGING="${FLUTTER_LLDB_DEBUGGING:-false}"
    exec flutter run --debug -d "$device"
    ;;
  profile)
    flutter build ios --profile
    app=build/ios/iphoneos/Runner.app
    if [[ $(plutil -extract CFBundleIdentifier raw "$app/Info.plist") != dev.stol.thingviewer.dev ]]; then
      echo "Refusing to install an app other than ThingViewer Dev." >&2
      exit 1
    fi
    exec xcrun devicectl device install app --device "$device" "$app"
    ;;
  *)
    exit 2
    ;;
esac
