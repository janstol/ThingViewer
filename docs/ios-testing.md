# iOS release testing

Manual checks that automated tests cannot cover. Use disposable channels and made-up keys, and keep keys, full URLs and raw backups out of bug reports.

## Local network

Needs a physical iPhone and a clean Release installation, because Debug and Profile builds can trigger the prompt on their own. See [Apple TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy).

1. Open a channel on thingspeak.com. No prompt should appear.
2. Add a channel on a local server and deny access. The app should explain how to restore it, and the public channel should still work.
3. Allow access in Settings, return and retry.
4. Pin a local field, revoke access and refresh. The last value should stay and the pin should open its channel. Restore access and retry.
5. Try trusted HTTPS, HTTP, a `.local` name, an IP address, a custom port and path, a bad certificate and a wrong key. Only the wrong key should show the authentication error.

## Private channels and backups

1. Add a private channel, force-quit and reopen. It should still load.
2. Change its key, then delete it and add it again. Changing the server address should clear the key field.
3. Export with and without keys. Import each file on an empty installation and next to a matching channel.
4. Update from the previous build without uninstalling. Channels, keys, pins and settings should stay.

## Layout and accessibility

Check a small and a large iPhone, in portrait and landscape.

1. Go back from a chart with an edge swipe, also after a pinch.
2. Pinch and change the range of line and column charts. Nothing should draw over the axis labels.
3. Fill in the channel form and the chart dialogs with the keyboard open.
4. Repeat in dark mode and at the largest text size: `xcrun simctl ui <simulator-id> content_size accessibility-extra-large` and `xcrun simctl ui <simulator-id> appearance dark`.
5. Use VoiceOver on a physical iPhone. Simulators cannot run it.

## iPad windows

The app shows two panes from 600 logical pixels. Turn on Windowed Apps in **Settings > Multitasking & Gestures** and resize the window across that width in both directions.

1. The selected channel, scroll positions, unsaved input and chart zoom should stay.
2. The window controls should not cover the back button.
3. Try Split View, both orientations, a pointer and a hardware keyboard.
