#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

assets=ios/Runner/Assets.xcassets
source_icon="$assets/AppIcon.appiconset"
target="$assets/AppIconDev.appiconset"
tmp=$(mktemp -d)
trap 'rm -f "$tmp/ribbon.png" "$tmp/icon.png"; rmdir "$tmp"' EXIT

rsvg-convert res/images/dev-ribbon.svg -o "$tmp/ribbon.png"
magick "$source_icon/Icon-App-1024x1024@1x.png" "$tmp/ribbon.png" -composite -strip -alpha off "$tmp/icon.png"
mkdir -p "$target"
cp "$source_icon/Contents.json" "$target/"
for icon in "$source_icon"/*.png; do
  size=$(magick identify -format '%wx%h' "$icon")
  magick "$tmp/icon.png" -resize "$size" -strip "PNG24:$target/$(basename "$icon")"
done
