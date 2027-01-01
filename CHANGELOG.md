# Changelog

All notable changes to this project are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added

- On iOS, connection errors for self-hosted servers now explain how to check Local Network access.
- Charts and the pinned fields editor now have a Retry button. Retrying a preset such as Last hour includes the latest readings. Custom ranges stay fixed.

### Changed

- Tapping a pin that failed to refresh opens its channel so you can see the error and retry.
- Secure connection failures now suggest checking the certificate and hostname. Requests with an API key or credentials in the server URL hide server error details that could expose those credentials.

### Fixed

- On Android, saving a channel no longer drops a private read key stored on a later duplicate of the same channel.
- Backup import now shows an error and lets you retry if the selected file becomes unavailable or contains invalid UTF-8.
- Importing a backup no longer leaves a copy of the file, which can contain read API keys, in the app's temporary folder.
- Tapping outside the fields or dragging the channel form now closes the keyboard. On iPhone the number pad has no Done key, so it could not be closed.
- Zoomed charts no longer draw over the axis labels and the screen edge. Values past a manual Y-axis min or max stay inside the chart.
- With large text on a small screen in landscape, the chart and table now scroll instead of overflowing or showing no rows.
- Chart title, axis label and axis limit dialogs now fit above the keyboard in landscape.
- Field values, pinned fields and channel form errors are no longer cut off at large text sizes.
- On Android 14 and later, chart axis labels no longer wrap at large text sizes.
- Screen readers now read each chart range name once.
- Resizing the window or rotating the device no longer resets the channel list, the open channel or their scroll positions. A channel opened in a narrow window stays selected when the window gets wide enough for the split view.
- Channel settings changed in the split view are no longer reverted after the window is resized.
- On iPad, the window controls no longer cover the back button in a resized window.
- Page Up and Page Down on a hardware keyboard no longer fail in the split view.

## [0.15.1] - 2026-11-21

### Fixed

- The chart's time axis labels no longer sit under the system navigation bar, where they were cut off with three-button navigation ([#40](https://github.com/janstol/ThingViewer/issues/40)).

### Changed

- Bumped AGP to 9.3.1, Gradle to 9.5.0 and the Kotlin Gradle Plugin to 2.4.20, the versions Flutter 3.50 now recommends. AGP 9.3's lint needs a Java 21 runtime, so `mise.toml` and the CI workflows now use JDK 21. The app still targets Java 17 bytecode.

## [0.15.0] - 2026-11-21

### Added

- Channel settings, opened with the new button on a channel's screen. They're included in backups. Editing the channel ID, server and API key has moved there too, under "Connection".
- A default range for every chart in a channel. A field with its own default range keeps it, and the field's "Default" option now shows the channel's range.
- "Remember selected range" for a channel (off by default). When it's on, charts in that channel open with the last range you picked until the app is closed, so you don't have to pick it again for every field.

### Changed

- The API key is hidden while you type or edit it. Tap the eye button to show it.

### Fixed

- On the web and desktop, each channel in the list showed two drag handles. It now shows one, and you drag the channel by it.

## [0.14.1] - 2026-11-15

### Fixed

- Chart time axis labels now follow the visible range: times of day for short ranges like the last hour or 24 hours (with the date at midnight), dates for longer ones, on round steps aligned to local time. Previously every label showed only a date, so a 24-hour chart read "14.11.2026, 14.11.2026, 15.11.2026...".
- Chart axes no longer draw an extra label at the exact minimum and maximum that overlapped the neighbouring labels. The exact minimum and maximum are still shown in the stats row above the chart.
- On tablets, the add channel button no longer floats over the channel detail panel, where it covered field values. It now sits in the channel list panel.
- The chart tooltip now fits the timestamp on one line. With timezone display turned on, the UTC offset used to wrap onto its own line.
- The table view's page buttons no longer sit under the system navigation bar.

### Changed

- Settings, chart settings, pinned fields, add channel, import, recovery, status log and the table view no longer stretch across the whole screen on tablets. Their content is now capped at a readable width and centred.

## [0.14.0] - 2026-11-15

### Added

- Quick range buttons above the field chart: last hour, last 24 hours, last 7 days and last 30 days, each ending at the current time, plus a custom range button for picking From/To. They replace the date-range chip and filter sheet ([#35](https://github.com/janstol/ThingViewer/issues/35)).
- Per-field "Default range" chart setting, so a chart can open on one of the presets instead of the last 7 days ([#35](https://github.com/janstol/ThingViewer/issues/35)).
- An empty chart for a field that stopped reporting now says when its last reading was and offers a "Show last reading" button that moves to a window containing it.

### Changed

- A field chart now always opens on the last 7 days ending now. Previously, for a field that had stopped reporting, the window ended at its last reading instead.
- Bumped Flutter to 3.50.0 (Dart 3.14.0) in `mise.toml` and all CI workflows, and AGP to 9.1.1 (Flutter 3.50's minimum). Moved Material and Cupertino imports to the new `material_ui` and `cupertino_ui` packages, since `package:flutter/material.dart` is deprecated as of 3.50. Also bumped `fl_chart` to 1.3.1 and `file_picker` to 13.3.3, and refreshed the lockfile.

## [0.13.0] - 2026-10-11

### Fixed

- A successful (HTTP 200) response carrying something other than usable feed data left the channel detail, field chart and pinned-field screens stuck on a spinner with no error and no way to retry. This covers an HTML error or captive-portal page, truncated JSON, and a ThingSpeak error object delivered under a 200 status. Such a response is now reported as a readable error, an auth error object under 200 is recognised as a credentials failure, and a single junk feed entry no longer discards the rest of an otherwise good response.
- Quarantined (unreadable) prefs data could be silently deleted by an ordinary save: after a partial salvage, saving the salvaged subset back made the primary key parse cleanly again, and the next load then discarded the quarantine holding the entries that were never recovered. The quarantine is now the source of truth for "there is unresolved data" until an explicit Discard in the recovery screen resolves it.
- A field chart's date-range cache could mark a truncated (page-budget-exhausted) fetch as fully covered, so re-applying the same range silently dropped the truncation warning, and an older subrange within the cache's overall span could read as an empty result instead of being fetched. Only the range actually proven complete is now recorded as covered.
- Fetching a wide date range for a dense field could stop pagination early, or loop without making progress, when a full page's entries were all null/non-numeric/non-finite for that field — losing every older reading in the range. Pagination now walks the raw feed's timestamps rather than the timestamps of values that happened to parse.
- The channel detail screen could show or persist older data after an edit or an overlapping refresh: when two fetches overlapped, or the channel was edited while a fetch was in flight, the older response could replace the newer values on screen and in the cached snapshot, and report obsolete metadata or a stale credentials failure back to the channel list. Responses from superseded requests are now dropped before any side effect.
- Pinned fields on the channel list could reappear after being unpinned or after their channel was deleted, when a pinned refresh was already in flight and landed afterward. The same stale response could also re-write a deleted channel's cached values back to storage. Superseded pinned refreshes are now dropped before touching the entries shown on screen or the snapshot cache.
- A malformed pinned field or a malformed/out-of-range chart override (e.g. `decimals: 100`) in an imported backup file could throw partway through applying the import, after channels and settings were already saved — leaving storage half-imported with no error shown. Malformed entries are now skipped and counted instead of aborting the file, and a write failure during apply now rolls back every prefs key the import touched.

### Changed

- Bumped Flutter to 3.47.7 (Dart 3.13.5) in `mise.toml` and all CI workflows, which fixes VoiceOver focus and tap frames on iOS. Also bumped `file_picker` to 13.1.0, `package_info_plus` to 10.2.2, `shared_preferences` to 2.5.6, `url_launcher` to 6.3.3 and `build_runner` to 2.16.2, and refreshed the lockfile.
- Bumped the Android Gradle Plugin to 9.1.0, Gradle to 9.3.1, and the Kotlin Gradle Plugin to 2.4.0, which required the `file_picker` 12 upgrade. On Android, saving a backup or CSV export now goes through the Storage Access Framework and returns a content URI instead of a file path; this doesn't change what's visible to the user.
- The field chart screen's bottom-pinned Filter button is replaced by a date-range chip in the header, above the stats row. The chip shows the currently active range and opens the same filter sheet, so the window is now visible without opening it, and the chart gets back the vertical space the button used to take. The empty and no-cached-data states keep their own centred Filter button. (The nav-bar-clearance test for the removed button is dropped along with it; the sibling test for the filter sheet's own Apply button stays.)
- The channel list's row subtitle now leads with a freshness line (when a cached snapshot has a value), with the server URL and channel id demoted to a smaller, muted line below. The channel list also updates live when a snapshot is written by the channel detail screen or a pinned-fields refresh, not just when a channel screen is popped.
- The channel detail screen's field rows now give the value more visual weight than the label, and pinned fields get their own "Pinned fields" section above the rest.
- Loading, empty, error, and loaded states now fade into each other on the channel list, channel detail, and field chart screens, instead of cutting hard from one to the next. The chart/table toggle on the field chart screen now crossfades too. A field's displayed value now briefly pulses its "changed" colour when a refresh actually changes it, so a value that changed reads differently from one that didn't.
- Tapping a field row on the channel detail screen now flies its label into the chart's AppBar title instead of cutting to the platform's default page transition, so the eye doesn't have to re-find what it just tapped. Skipped when the field has a custom chart title (morphing into a different string would read as a glitch) and for pinned fields opened from the channel list, since the wide/tablet layout can show the same field in two places at once.

### Accessibility

- All of the above motion honours the platform's reduce-motion setting: transitions and pulses complete instantly instead of just running faster. The field-label flight above is no exception — reduce-motion cuts straight to the destination screen with no flight.

## [0.12.0] - 2026-08-23

### Added

- The field chart screen now shows a stats row (count, sum, average, minimum, maximum) for the currently filtered date range, above the chart/table. Follows the "show change between readings" setting, so a counter field's sum reads as the total change over the window rather than the raw counter total. Each stat can be individually shown or hidden from a new "Stats bar" section in the field's chart settings.
- The field chart can now mark the minimum and maximum readings of the currently filtered series directly on the chart: a highlighted dot on line-family charts, plus a dashed reference line and value label on every chart type, including Column. Off by default, toggled per field from a new "Chart markers" section in the field's chart settings.

### Fixed

- Opening a pinned field's chart could show "No values for the selected date range" for a field that hadn't reported in over a week, even though the same field opened via the channel's field list showed its data. The chart's default 7-day window was anchoring on the current time instead of the field's last known reading.
- On Android 15+ with the 3-button navigation bar, the chart screen's Filter button and its date-range sheet's buttons were partly hidden behind the nav bar, as was the Save button on the add/edit channel screen when scrolled to the bottom.

### Changed

- Bumped the Flutter SDK to 3.47.0 (Dart 3.13.0), unblocking Dependabot updates for `intl`, `mockito`, and `build_runner` that were held back by the SDK's `flutter_localizations`/`flutter_test` version pins.
- Raised the iOS deployment target to 15.0 and the macOS deployment target to 12.0, following Flutter 3.47.0's minimums.

### Accessibility

- Section headings (Settings sections, the field table's Time/Value header) now use `Semantics(headingLevel: 1)` instead of `Semantics(header: true)`. Flutter 3.47.0 made the `header` property a no-op on Android and iOS; headings are announced correctly again.
- The new stats row's "Avg"/"Min"/"Max" entries are read aloud as "Average"/"Minimum"/"Maximum", not the abbreviated visible text.

## [0.11.1] - 2026-08-17

### Fixed

- On Android 15+ with the 3-button navigation bar, the last channel in the list could end up hidden behind the nav bar and/or the "add channel" button, with no way to scroll it further into view. On tablets, the last field on a channel's detail screen could be hidden behind the same button.

## [0.11.0] - 2026-08-14

### Added

- Each GitHub Release now also includes signed APKs (arm64-v8a and armeabi-v7a), for installing without the Play Store (e.g. via [Obtainium](https://github.com/ImranR98/Obtainium) on de-Googled Android). They're signed with the project's own upload key, separate from Play App Signing, so switching between the Play install and this one needs an uninstall/reinstall; use Settings → Backup to carry channels and settings across.
- Individual fields can now be pinned from the field chart screen or a dedicated Settings → "Pinned fields" picker. Pinned fields show their latest value and last-update age in a "Pinned fields" section above the channel list, which is now its own "Channels" section; tapping a pinned field opens its chart. Pull-to-refresh on the channel list refreshes pinned values, and the section renders cached values immediately, before the network refresh completes. Included in backup export/import.
- A "Last entry time" setting controls whether each field's "Last entry" line on the channel detail screen shows the timestamp, a relative age ("5 min ago"), or both (default). The age updates while the screen is open.
- The newest channel status message from ThingSpeak now shows on the channel detail screen, tappable to a log of recent status messages.
- A field whose readings are sparser than the channel detail screen's feed window (e.g. one value per few hundred entries) now still shows up, instead of being silently dropped.
- Field chart screen can now toggle to a paginated table view of the same data (timestamp and value, newest first).
- The table view can export the currently filtered range as a CSV file, with a choice of raw (UTC ISO timestamps, full-precision values) or formatted (current date/time and rounding settings) output.
- The channel detail screen now shows the last known field values immediately on open, from a per-channel cache, instead of a blank loading screen while it refreshes. A banner reports how old the cached data is, and stays up if a refresh fails. The pinned fields dashboard now reads from the same cache, so it also shows values immediately on a cold start with no network.
- Backup export now offers a choice between a full backup and one that excludes API keys, safe to share or attach to a bug report. Importing a keyless backup preserves an already-saved channel's key, or flags the channel as needing one re-entered.
- Storage that can't be read (corrupted or unrecognisable data) is now preserved instead of silently discarded. A new "Recover unreadable data" screen, reachable from Settings or a banner on the channel list, lets you restore from a backup, save the raw data to a file, or discard it. If the saved channel list itself is unreadable, the channel list screen shows this recovery flow directly instead of an empty list.

### Accessibility

- Screen reader support: channel list tiles, field list rows, field table rows, field settings rows, and the channel status row now announce as single items instead of separate fragments; the swipe-to-delete channel action is reachable as a screen reader action; decorative icons are hidden from screen readers; section headings are announced as headers.
- Field chart now exposes a single spoken summary (title, point count, range, latest value) instead of a stream of raw axis numbers; the underlying data stays available in the table view.
- Chart axis labels and other fixed-width text no longer clip at large system text sizes.
- Loading spinners and icon-only buttons that previously had no accessible name now do.
- The About dialog's link to the ThingSpeak website now meets the minimum touch target size and text contrast.
- Removed a duplicate Refresh control on the channel error screen, and reworded copy that assumed touch/visual context (e.g. "tap Edit above") or referenced a control by its generic type instead of its name.

### Changed

- Backup import now opens a preview screen showing exactly what the file contains and how it differs from what's currently saved, with a checkbox on every channel, chart override, pinned field, and app setting, instead of a single dialog forcing a choice between replacing everything or adding channels only. Unselected items are left untouched; a separate, off-by-default toggle lets you remove saved channels that are absent from the backup.
- Field chart pinch-zoom and panning are smoother, especially on dense channels: derived chart data is now cached instead of being recomputed on every frame.
- The channel detail screen loads faster, fetching channel info and feed data in parallel instead of sequentially.
- Release builds are now obfuscated, with debug symbols uploaded separately for de-obfuscating crash reports, and no longer bundle unused icon source images. Both reduce app size.

### Fixed

- The app no longer refuses to launch, with a "Something went wrong" dialog, on devices without the Google Play Store (e.g. de-Googled Android such as CalyxOS or GrapheneOS). The cause was a Play Console setting adding a Play Store installer check to distributed builds, not app code; the setting is now off.
- API requests now time out after 20 seconds instead of leaving the chart or detail screen on a spinner indefinitely on a stalled connection.
- Rapidly changing a field chart's date range no longer occasionally leaves a stale, older result on screen if a newer range finishes fetching first.
- Backup import and export now work on macOS instead of failing to open a file dialog.
- The web and macOS builds now use the ThingViewer icon instead of the default Flutter logo.
- Section headings (Settings, field settings, channel detail) now use a green shade with sufficient contrast against their background instead of one that failed WCAG AA (2.43:1 on white).

## [0.10.0] - 2026-07-27

### Added

- Channel descriptions from ThingSpeak are now shown on the channel detail screen.
- Website and source-code links (`url` / `github_url`) from ThingSpeak are now shown as buttons on the channel detail screen, when set.
- A "Start screen" setting lets you open the app directly on a chosen saved channel's detail screen instead of the channel list.
- Pull-to-refresh on the channel detail screen re-fetches the channel by swiping down, in addition to the existing AppBar refresh button.
- A "Timezone" setting (off by default) appends the UTC offset or zone name to the "Last entry" readout and chart tooltip.
- Per-field chart settings, reachable via a new AppBar button on the field chart screen: chart type (line, spline, or step), a custom title, X/Y axis labels, Y-axis min/max, fixed decimal rounding, and a "show change between readings" toggle for turning a monotonically increasing counter into a per-reading rate. Settings are local to the app and persist per field.
- A Column chart type, added to the per-field chart type picker above. Bars support the same pinch-zoom and pan as the other chart types, and dense windows are automatically downsampled for display.
- A "Source code" link to the app's GitHub repo, added to the Settings → Info section.
- The channel description on the channel detail screen is now selectable, so it can be copied.
- Saved channels can now be edited (server URL, channel ID, public/private, API key) via a new edit button on the channel detail screen, instead of requiring delete-and-re-add.
- The channel list now shows an "Authentication failed" indicator on any saved channel whose last refresh failed due to invalid credentials.
- A Settings → Backup section lets you export saved channels, app settings, and per-field chart overrides to a single JSON file (including API keys, so private channels restore without needing to be re-authenticated), and import that file back in with a choice of replacing everything or only adding channels not already saved.

### Fixed

- Field values are no longer rounded to 2 decimal places on the channel detail readout and chart tooltip, which flattened high-precision channels into apparently unchanging graphs. Values now show a minimum of 2 and a maximum of 6 decimal places.
- Field charts now paginate past ThingSpeak's 8000-entry-per-request cap instead of silently showing only the newest ~8000 points of a requested range. A notice is shown if a range is so dense the app's page budget is exhausted before the full range is covered.
- The channel detail screen now fetches the last 100 entries (was 1) before deciding which fields have no data, so fields not written in the very latest entry no longer disappear from the field list and become unreachable.
- Re-selecting a date range that falls in the gap between two previously viewed ranges now fetches from the API instead of incorrectly serving an empty/partial result from cache.
- `NaN`/`Infinity` field values (and numeric-typed, not just string-typed, JSON field values) from the ThingSpeak API no longer blank an entire chart or throw; they are parsed without error and non-finite readings are skipped. Feed values are also sorted by timestamp after parsing, since ThingSpeak orders `feeds` by entry ID rather than time.
- The field chart filter sheet's From/To fields are tappable again and now let you pick a time in addition to a date, so choosing "today" as the end date includes today's readings instead of excluding them. Values are clamped so From/To can't cross each other or exceed the current time.
- A field chart's default view now anchors to the field's last known reading instead of always to the current time, so a field that hasn't reported recently no longer opens on an empty "No values for the selected data range" chart.

### Changed

- Settings screen tiles are now grouped under section headers (Appearance, General, Date & time, Info).
- Bumped the Flutter SDK to 3.44.8, unblocking Dependabot updates for `path_provider`, `package_info_plus`, and `mockito` that require a newer Dart SDK.
- Enabled optimized resource shrinking for release builds (Android Gradle plugin 8.13.2, Gradle 8.14.5), reducing app bundle size. Removed the deprecated Jetifier flag.
- macOS Runner now embeds Flutter plugins via Swift Package Manager instead of CocoaPods, following Flutter 3.44.8's default. `Podfile.lock` no longer lists plugin pods.
- The Add Channel form's API key field now names the exact key to paste: the channel's Read API Key, not the Write or account User API Key.

## [0.9.0] - 2026-07-25

Open-source release: rewritten from a BLoC/get_it/clean-architecture layout into a flat `ChangeNotifier` app, with a one-time Hive → SharedPreferences migration to carry existing users' channels and settings across.

### Added

- Material 3 theme with explicit brand colour roles (blue app bar, green FAB) restoring the look of the earlier Material 2 release.
- `BrandColors` theme extension for chart/data-accent colours with WCAG AA-compliant contrast in both light and dark mode.

### Fixed

- Custom server URLs (self-hosted ThingSpeak instances) no longer drop the port or base path when building API requests.
- API keys are no longer at risk of appearing in device logs on request failure.
- Charts for a field with a single data point no longer produce a zero-width x-axis range.
- Selected channel-list tiles no longer render their text/icon in brandGreen (2.43:1 on white, fails WCAG AA); selection is conveyed by the tile background only.

### Changed

- Migrated from Hive/get_it/BLoC to `SharedPreferences` + `ChangeNotifier`.
- Updated dependencies to their latest versions compatible with existing constraints (`build_runner`, `equatable`, `path_provider_android`, and others).

[0.15.1]: https://github.com/janstol/ThingViewer/releases/tag/v0.15.1
[0.15.0]: https://github.com/janstol/ThingViewer/releases/tag/v0.15.0
[0.14.1]: https://github.com/janstol/ThingViewer/releases/tag/v0.14.1
[0.14.0]: https://github.com/janstol/ThingViewer/releases/tag/v0.14.0
[0.13.0]: https://github.com/janstol/ThingViewer/releases/tag/v0.13.0
[0.12.0]: https://github.com/janstol/ThingViewer/releases/tag/v0.12.0
[0.11.0]: https://github.com/janstol/ThingViewer/releases/tag/v0.11.0
[0.10.0]: https://github.com/janstol/ThingViewer/releases/tag/v0.10.0
[0.9.0]: https://github.com/janstol/ThingViewer/releases/tag/v0.9.0
