import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/channel.dart';
import '../models/channel_snapshot.dart';
import 'checked_write.dart';
import 'storage_recovery.dart';

const _kChannelSnapshotsKey = 'channelSnapshots';

/// Persists the last-known state of each channel using SharedPreferences.
///
/// Modelled on `FieldSettingsStorage`. Keyed by `<serverUrl>|<channelId>`,
/// same separator rationale as there. Deliberately not part of the backup
/// format — this is derived data, re-populated on the next successful fetch,
/// and would bloat the export.
///
/// A [ChangeNotifier] because it is the shared single instance and [save] is
/// its only mutation point — the channel list reacts to a snapshot written by
/// the channel detail screen or a pinned-fields refresh through this, not
/// through any navigation callback.
class ChannelSnapshotStorage extends ChangeNotifier {
  final SharedPreferences _prefs;
  late Map<String, ChannelSnapshot> _snapshots;
  StorageIssue? _issue;

  ChannelSnapshotStorage(this._prefs) {
    _applyLoad(_load(_prefs));
  }

  StorageIssue? get issue => _issue;

  String? get corruptRaw => quarantinedRaw(_prefs, _kChannelSnapshotsKey);

  Future<void> discardCorrupt() async {
    await clearQuarantine(_prefs, _kChannelSnapshotsKey);
    await _prefs.remove(_kChannelSnapshotsKey).checked();
    reload();
  }

  static LoadOutcome<Map<String, ChannelSnapshot>> _load(
    SharedPreferences prefs,
  ) => decodeStoredMap(prefs, _kChannelSnapshotsKey, ChannelSnapshot.fromJson);

  void _applyLoad(LoadOutcome<Map<String, ChannelSnapshot>> outcome) {
    _snapshots = outcome.value;
    _issue = outcome.issue;
  }

  String _key(Channel channel) => '${channel.serverUrl}|${channel.id}';

  ChannelSnapshot? snapshotFor(Channel channel) => _snapshots[_key(channel)];

  Future<void> save(Channel channel, ChannelSnapshot snapshot) async {
    final key = _key(channel);
    final existing = _snapshots[key];
    _snapshots[key] = existing == null
        ? snapshot
        : snapshot.mergedWith(existing);
    try {
      await _persist();
    } catch (_) {
      // Refresh results remain usable in memory even when the cache cannot be saved.
    }
    notifyListeners();
  }

  Future<void> remove(Channel channel) async {
    if (_snapshots.remove(_key(channel)) != null) {
      await _persist();
      notifyListeners();
    }
  }

  /// Re-keys the entry stored under [from]'s identity onto [to]'s, for when
  /// an edited channel's server URL and/or id changes.
  Future<void> migrateChannel(Channel from, Channel to) async {
    final snapshot = _snapshots.remove(_key(from));
    if (snapshot == null) return;
    _snapshots[_key(to)] = snapshot;
    await _persist();
    notifyListeners();
  }

  Future<void> _persist() => _prefs
      .setString(
        _kChannelSnapshotsKey,
        jsonEncode(_snapshots.map((k, v) => MapEntry(k, v.toJson()))),
      )
      .checked();

  /// Re-reads the in-memory cache from [_prefs], picking up any changes
  /// written directly to storage since construction.
  void reload() {
    _applyLoad(_load(_prefs));
    notifyListeners();
  }
}
