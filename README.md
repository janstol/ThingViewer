<p align="center">
  <img src="docs/images/icon.png" alt="ThingViewer app icon" width="128" height="128">
</p>

<h1 align="center">ThingViewer</h1>

<p align="center">View and chart your ThingSpeak channel data on Android.</p>

<p align="center">
  <a href="https://play.google.com/store/apps/details?id=dev.stol.thingviewer">
    <img src="docs/images/google-play-badge.png" alt="Get it on Google Play" height="72">
  </a>
</p>

<p align="center">
  <img src="docs/screenshots/phone/01_list_light.png" alt="Channel list with live pinned air quality readings" width="240">
  <img src="docs/screenshots/phone/02_chart24_dark.png" alt="Temperature chart for the last 24 hours in dark mode" width="240">
  <img src="docs/screenshots/phone/03_detail_light.png" alt="Channel detail showing the latest value of each field" width="240">
</p>

<p align="center">
  <img src="docs/screenshots/tablet/03_split_dark.png" alt="Channel list and channel detail side by side on a tablet in dark mode" width="760">
</p>

ThingViewer is an open-source Android app, built with Flutter, for viewing and visualizing data from [ThingSpeak](https://thingspeak.com/) channels. You can also try the [web demo](https://janstol.github.io/ThingViewer/).

## Features

- Public and private channels (Read API Key) on thingspeak.com or your own server
- Pinned fields with their latest values at the top of the list
- Last known values available offline
- Line, spline, step, column and scatter charts for preset or custom ranges, with minimum, maximum, average and sum
- Chart settings for each field: title, axis, rounding, default range, and changes between readings for counters
- Table of readings with CSV export
- Up to 80,000 readings in one chart, past ThingSpeak's limit of 8,000 per request
- Backup and restore in one JSON file, with a preview of what an import changes
- List and detail side by side on tablets
- Light and dark theme, configurable date and time formats

A full backup contains your read keys in plain text, so keep it private or export **Without API keys**.

An iOS version is in testing. See [ThingViewer on iPhone and iPad](docs/ios.md) for local servers, private channels and backups.

## Installation

Google Play is the recommended source and gets automatic updates.

Each [GitHub Release](https://github.com/janstol/ThingViewer/releases/latest) also includes signed APKs (arm64-v8a and armeabi-v7a), for installing without the Play Store, e.g. on de-Googled Android (CalyxOS, GrapheneOS). Works with [Obtainium](https://github.com/ImranR98/Obtainium) for auto-updates.

The GitHub APKs are signed with a different key than the Play Store version (Play re-signs apps with its own key), so switching between the two isn't an in-place update: uninstall the old one first, then use Settings → Backup to carry your saved channels and settings across.

## Requirements

Android 7.0 (API 24) or newer.

## Development

[![CI](https://github.com/janstol/ThingViewer/actions/workflows/ci.yml/badge.svg)](https://github.com/janstol/ThingViewer/actions/workflows/ci.yml)

See [`docs/development.md`](docs/development.md) for setup, running tests, release builds and the tech stack.

## License

[MIT](LICENSE)
