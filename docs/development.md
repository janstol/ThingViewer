# Development

[![CI](https://github.com/janstol/ThingViewer/actions/workflows/ci.yml/badge.svg)](https://github.com/janstol/ThingViewer/actions/workflows/ci.yml)

## Requirements

- [mise](https://mise.jdx.dev/) — manages the Flutter version (`mise.toml` pins it)
- Flutter 3.50.0 / Dart 3.14.0

Commands below assume an activated mise shell (`mise activate` / `mise shell`). If mise isn't activated, prefix each command with `mise exec --`, e.g. `mise exec -- flutter test`.

## Setup

```bash
# Install Flutter via mise
mise install

# Install dependencies
flutter pub get

# Generate mocks (needed after changing @GenerateMocks annotations)
dart run build_runner build
```

## Running

```bash
flutter run
```

### iPhone and iPad

Debug and Profile share the bundle ID `dev.stol.thingviewer.dev`, the name ThingViewer Dev and an icon with a yellow DEV stripe. Installing one replaces the other and keeps the same development data. Release builds, including TestFlight, use `dev.stol.thingviewer` and the original ThingViewer icon. Their saved channels and settings are separate.

Open `ios/Runner.xcworkspace` in Xcode and check the signing team for Runner. Pair the device with the Mac, enable Developer Mode and unlock it. With one available physical iOS device, run either command from the project root.

```bash
mise run install:device  # Install Profile for standalone use from the home screen
mise run run:ios         # Launch Debug with Flutter attached for hot reload
```

With multiple devices, find the physical device ID using `mise exec -- flutter devices` and prefix either command with `IOS_DEVICE`, for example `IOS_DEVICE="your-device-id" mise run install:device`. Use `mise exec -- flutter run -d <simulator-id>` for a simulator.

`run:ios` uses Xcode to attach the debugger because Flutter 3.50's direct LLDB connection can stall on iOS 27. Allow Xcode automation if macOS prompts you. To try the direct connection, run `FLUTTER_LLDB_DEBUGGING=true mise run run:ios`.

After changing the production icon, run `mise run icons:ios-dev` on macOS with ImageMagick and librsvg installed. The generator overlays `res/images/dev-ribbon.svg` on the 1024 px iOS icon and creates the matching sizes in `AppIconDev.appiconset`. Only icon regeneration needs those tools.

Manual test steps for a release are in [ios-testing.md](ios-testing.md).

## Tests & analysis

```bash
flutter test
flutter analyze
```

## Release builds

Create `android/key.properties` with your keystore credentials:

```
storePassword=...
keyPassword=...
keyAlias=...
storeFile=path/to/keystore.jks
```

Then build:

```bash
flutter build apk          # Android APK
flutter build appbundle    # Android App Bundle (Play Store)
```

### iOS

`mise run release:ios` archives the app and uploads it to App Store Connect for TestFlight. It needs a clean working tree and an App Store Connect API key with the Admin role. Put the key file in `~/.appstoreconnect/private_keys` and set `ASC_KEY_ID` and `ASC_ISSUER_ID` in `mise.local.toml`, which git ignores.

```bash
mise run release:ios -- --no-upload         # Archive and export a signed IPA locally
mise run release:ios                        # Upload the version from pubspec.yaml
mise run bump:build                         # Raise and commit the build number before uploading again
```

The build number in `pubspec.yaml` is one counter for Android and iOS. Raise it by 1 before every store upload, including a new version, and never reset it.

An upload tags the commit `ios-v<version>-<build>` locally. Tags starting with `v` trigger the Android release.

## Updating app icons

Edit `res/images/thingviewer_icon.png` (and `thingviewer_icon_foreground.png` for the adaptive foreground layer), then regenerate:

```bash
dart run flutter_launcher_icons
```

The README icon (`docs/images/icon.png`) is a separate 256px rounded copy and needs updating by hand.

## Platforms

Android is the actively supported and tested target. Web is built and deployed to the [demo](https://janstol.github.io/ThingViewer/) on every push, but isn't covered by automated tests. Android and web are built on every pull request; iOS/macOS/Windows/Linux are build-checked weekly in CI, but aren't otherwise supported or tested.

## Tech stack

| Concern | Library |
|---|---|
| HTTP | `http` |
| Local storage | `shared_preferences` |
| File picking | `file_picker` |
| Charts | `fl_chart` |
| Localisation | Flutter built-in ARB (`intl`) |
| App info | `package_info_plus` |
| URL handling | `url_launcher` |
| State management | `ChangeNotifier` + `ListenableBuilder` (built-in) |
