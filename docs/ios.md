# ThingViewer on iPhone and iPad

## Self-hosted servers

Enter the base URL of your ThingSpeak-compatible API in **Server URL**, for example `https://sensor.example.org:8443/thingspeak`. ThingViewer adds the channel and field paths.

- Use HTTPS with a certificate that the device trusts and that matches the hostname or IP address. ThingViewer does not bypass certificate checks.
- Plain HTTP works too, but exposes the key and readings in transit. Servers and proxies may log the key even with HTTPS.
- Proxy URLs with a username and password work, but the app displays and saves them as part of the address.

### Local network access

iOS asks for permission on the first request to a server on your network. Choose **Allow**, then tap **Retry** or refresh if the request already failed.

To allow it later, enable ThingViewer under **Settings > Privacy & Security > Local Network** (**Privacy > Local Network** on older versions). If it still fails, check Wi-Fi, the server name, the port and the server itself. Channels on thingspeak.com do not need this permission.

## Private channels

Read API Keys are kept in the Keychain of that device and do not move to another one, even with a device backup. On a new device, restore a full backup or edit each private channel to enter its key again.

Keychain items [may survive uninstalling the app](https://developer.apple.com/forums/thread/36442), and a new installation cannot read the old ones. To remove the keys, delete your private channels before uninstalling.

## Backups

A full backup contains your read keys in plain text, so keep the file private. **Without API keys** leaves them out, but still includes channel names, server addresses and settings. Importing such a file keeps the keys already saved for the same server and channel ID.

Recovery files for unreadable data may also contain keys.
