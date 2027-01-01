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

#### Checking local network access

Use a disposable signed Release installation on a physical iPhone with a clean permission state, no debugger and no saved channels or pins. Preserve existing installs, including TestFlight, and never reset device-wide privacy settings. [Flutter debugging](https://docs.flutter.dev/platform-integration/ios/ios-debugging) can trigger a prompt in Debug and Profile independently of channel requests. Use the simulator for layout only. See [Apple TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy).

1. Prepare a controlled ThingSpeak-compatible server on the same Wi-Fi with known numeric readings, metadata, history and both keyless and disposable keyed channels. Check DNS, reachability and certificate names independently. Run the normal app entry point with its HTTP client for every case.
2. Launch cold, add public channel 9 on `https://api.thingspeak.com`, open detail and a chart and refresh. Expect no LAN prompt. Deny the first local request and check that recovery instructions appear and the public channel still works.
3. Enable ThingViewer in Settings under Privacy & Security (Privacy on older iOS), then Local Network. Return and retry. Also test Allow on a separate clean installation. The first request may finish before the prompt is answered.
4. Save a local channel and pin. Revoke access and refresh. Check cached values, the failed pin's detail, chart and pin editor, then restore and retry. Check backgrounding, resuming and relaunching, including persisted channels if iOS ends the process.
5. Check trusted HTTPS by hostname and by LAN IP with a matching certificate, single-label and .local names, a custom port and path prefix, and keyless HTTP by name and IP. Check actual readings and chart values. Compare a bad certificate, unreachable host and wrong key. Only a credential error should set the authentication badge.
6. Inspect UI and device logs for a synthetic key and its encoded forms. Never copy secrets, URLs containing keys, headers or response bodies into reports. Record device, OS, SDK, build mode, prompt timing, expected and actual outcomes and gaps. For transport diagnostics record only exception type and numeric OS code. Repeat on iPad when available.

**Verification.** Flutter 3.50.0 on macOS passed HTTP loopback reads through a custom port and path using `ThingSpeakApi(http.Client())`. Unsigned iOS builds retained the purpose string, minimum iOS 15 and both expected app identities. Only Debug and Profile had the Flutter VM Bonjour entry. No build had an ATS exception. A Debug run on the iPad (A16) simulator with iPadOS 27.2 showed the recovery message in the split view after a failed localhost request.

On 2026-12-31, the tester reached a keyless HTTP channel on a Mac by LAN IPv4 address from an iPhone. After installing the ThingViewer Dev Profile build from `b374d7e`, the tester confirmed that the cached refresh banner gave recovery instructions with Local Network disabled, refresh worked after restoring access, and the Mac's `.local` hostname resolved.

With Local Network disabled, the tester confirmed that a failed pin retained its last reading and opened channel detail with recovery instructions. The Last hour chart showed Retry and loaded after access was restored. Public ThingSpeak channel 9 still loaded readings and charts while LAN access was disabled.

Still open are the clean Release prompt sequence, HTTPS and certificate checks, single-label names, keyed requests and device logs, relaunch and physical iPad checks.

#### Checking private channel storage

Use disposable private channels and synthetic keys. Check that changing the server clears the form key before validation. After saving, force-quit and reopen the app, rotate the key, delete the channel and add it again. Test recovery from both export modes on an empty install and with a matching channel. Repeat with the same ID on a different server. Keep raw JSON, keys and request URLs out of reports.

The iOS store stages and verifies new Keychain items before saving references. A protected rollback snapshot covers dependent preference writes. UserDefaults writes are asynchronous, so an abrupt interruption can still lose recent changes. Preserve a full backup securely if manual re-entry would be difficult.

**Verification, 2026-12-31.** On an iPhone 17 simulator with iOS 27.2, RunnerTests covered generic password creation, lookup, deletion, accessibility, separate Dev and production service names, error mapping and a 256 KiB recovery item. A seeded preferences upgrade removed the synthetic read key and retained the channel reference across cold starts. The unsigned Release build retained iOS 15 as its minimum. The signed ThingViewer Dev Profile build 0.15.1 (1501) installed and launched on an iPhone 16 Pro running iOS 27.3.1. Private reads, edits, relaunch, deletion, re-addition and both restore flows still need hands-on verification on the phone.

#### Checking iPhone navigation, charts and accessibility

Use a small and a large simulator, for example an iPhone SE (3rd generation) and a Pro Max, then repeat on a physical phone. `xcrun simctl ui <simulator-id> content_size accessibility-extra-large` and `xcrun simctl ui <simulator-id> appearance dark` switch the text size and theme. Simulators cannot run VoiceOver.

**Verification, 2027-01-01.** Debug builds based on `bf84975` with Flutter 3.50.0 and Xcode 27.3, driven with XCUITest touch events against public channel 9. Devices were simulators with iOS 27.2: iPhone SE (3rd generation), 375 x 667, and iPhone 18 Pro Max, 440 x 956.

| Scenario | Result on both sizes |
|---|---|
| Completed and cancelled edge swipe from the chart, back button | Passed, one route at a time. Repeated after a pinch |
| Portrait and landscape safe areas: list, detail, chart, table, pager, filter sheet | Passed |
| Channel form with the software keyboard | Fixed: the number pad could not be closed. Validation, saving a public channel and cancelling an edit passed |
| Chart title and Y-axis dialogs, decimal and negative input, cancel | Fixed: they overflowed on the SE in landscape |
| Presets, custom From and To, cancel at the date and time steps, apply | Passed |
| Line and column pinch, range change refit, line tooltip | Fixed: a zoomed line ran over the axis labels and to the screen edge, and values past a manual Y max ran over the stats |
| Website and Settings links handing off to Safari and returning, background and resume on a custom range | Passed. Page loading in Safari was not checked |
| Cold launch | Saved channel and pin were kept |
| Dark mode at accessibility extra large text | Fixed: chart and table in landscape, clipped values, pinned row overflow, truncated form errors |
| Accessibility tree | Fixed: range names were announced twice. Other labels, the chart summary, statistics and table rows were present |

`test/screens/phone_layout_test.dart` and the iOS cases in `test/a11y_test.dart` cover the fixes, with pixel checks for the chart bounds.

The shared changes were also checked on an Android 15 emulator with three-button navigation, at the default text size and at 2x on a 360 x 640 window, in both orientations. Pinch, range change, table paging, the channel form keyboard, the custom range sheet and the title dialog passed. Android 14 and later scale large sizes less than small text, which had left the landscape table without rows and wrapped the axis labels. Both are fixed. When the chart screen is too tall to fit, a pinch that also moves vertically scrolls it. TalkBack was not run, only the labels and selected state it reads were inspected.

Still open on a physical iPhone: everything above by hand, VoiceOver focus order and return, validation announcements, row actions, and two-finger pan. Also untested on simulators: saving a private channel and column tooltips by touch.

#### Checking iPad multitasking and window resizing

The channel list switches between one and two panes at 600 logical pixels. In Settings under Multitasking & Gestures pick Windowed Apps, then drag the bottom right corner of the window. Long-press the green window button for Split View. Watch the selected channel, scroll positions, unsaved input and chart zoom while crossing the breakpoint in both directions.

**Simulator verification, 2027-01-01.** Debug builds with Flutter 3.50.0 and Xcode 27.3 on an iPad Pro 11-inch (M5) simulator with iPadOS 27.2, driven with XCUITest touch, pointer and keyboard events against public channels. Window widths ranged from 375 to 834.

| Scenario | Result |
|---|---|
| Free resizing, portrait, both landscapes, full screen, Split View next to Settings | Passed with the fixes below |
| List and detail scroll positions, selection, start channel | Fixed: crossing the breakpoint reset them |
| Channel settings changed in the split view | Fixed: a resize could bring back the old settings and save them |
| Back button in a resized window | Fixed: the window controls covered it. The app bar now sits below them, and full screen has no extra gap |
| Channel form draft, chart title dialog, custom range sheet, date and time pickers | Passed. The title dialog was only resized in widget tests, because the software keyboard covered the resize corner |
| Chart zoom, table page and table scroll position | Passed |
| Pointer click and wheel, Tab, Shift-Tab and Space | Passed |
| Dark mode at accessibility extra large text | Passed in the channel list and detail |

**Automated checks.** `test/screens/resize_test.dart` resizes one mounted app through 599, 600 and 601 in both directions with fixed data. It also covers a short landscape window, large text, mouse and keyboard input, and deleting or editing a channel across a resize. Page Up and Page Down used to fail in the split view when focus was outside both lists, which it covers too. `test/a11y_test.dart` checks the resized split view in both themes. The window control inset is native code and was only checked on the simulator.

The shared layout was also checked on an Android 15 phone emulator with three-button navigation: rotation with the list and with a channel open, back, the channel form, a chart opened from the split view, and split screen next to Settings. All passed after fixing a second add button and misplaced field labels that showed briefly when the window became wide. The predictive back gesture and Android tablets were not tested.

Limits: the simulator could not produce exactly 599, 600 or 601, and synthetic Enter and Esc never reached the app, so both are covered by widget tests only. Trackpad pinch on a chart was not tested. Nothing here was checked on a physical iPad.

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
