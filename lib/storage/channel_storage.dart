import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/channel.dart';
import 'checked_write.dart';
import 'credential_store.dart';
import 'storage_recovery.dart';

const _channels = 'channels';
const _raw = 'channels.corrupt';
const _meta = 'channels.corrupt.meta';
const _recovery = 'channels.recovery';
const _journal = 'channels.rollback';
const _active = 'channels.activeRefs';
const _pending = 'channels.pending';
const _reference = 'credentialRef';

class RollbackIncomplete implements Exception {}

class ChannelStorage {
  final SharedPreferences _prefs;
  final CredentialStore? _store;
  StorageIssue? _issue;
  List<Channel> _committed = [];
  Map<Channel, String> _references = {};
  String? _damaged;
  Future<void> _tail = Future.value();
  bool _blocked = false;

  ChannelStorage(this._prefs) : _store = null;
  ChannelStorage._secure(this._prefs, this._store);

  static Future<ChannelStorage> secure(
    SharedPreferences prefs,
    CredentialStore store,
  ) async {
    final storage = ChannelStorage._secure(prefs, store);
    try {
      await storage._initialize();
      return storage;
    } catch (_) {
      // SharedPreferences updates its cache even when a write fails.
      await prefs.reload();
      throw StateError('Channel storage unavailable');
    }
  }

  StorageIssue? get issue => _issue;
  String? get corruptRaw =>
      _store == null ? quarantinedRaw(_prefs, _channels) : _damaged;
  String? get rawJson => _prefs.getString(_channels);

  List<Channel> loadChannels() => load().value;

  LoadOutcome<List<Channel>> load() {
    if (_store != null) return LoadOutcome(List.of(_committed), _issue);
    final outcome = decodeStoredList(_prefs, _channels, Channel.fromJson);
    _issue = outcome.issue;
    // Channel equality uses only server URL and ID. Keep the first row's order and settings, but recover a missing private key before the next write.
    final channels = <Channel, Channel>{};
    var conflicts = 0;
    for (final channel in outcome.value) {
      final first = channels[channel];
      if (first == null) {
        channels[channel] = channel;
        continue;
      }
      if (channel.isPublic || (channel.apiKey?.isEmpty ?? true)) continue;
      if (!first.isPublic && (first.apiKey?.isEmpty ?? true)) {
        channels[channel] = first.copyWith(
          apiKey: channel.apiKey,
          authError: false,
        );
      } else if (first.isPublic || first.apiKey != channel.apiKey) {
        conflicts++;
      }
    }
    if (conflicts > 0 && _issue == null) {
      final issue = StorageIssue(
        key: _channels,
        skipped: conflicts,
        total: false,
      );
      quarantine(_prefs, _channels, rawJson!, issue);
      _issue = issue;
    }
    return LoadOutcome(channels.values.toList(), _issue);
  }

  Future<String> _stage(Map<String, dynamic> payload) async {
    final random = Random.secure();
    final ref = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    await _track([ref]);
    final value = jsonEncode(payload);
    await _store!.add(ref, value);
    if (await _store.read(ref) != value) {
      throw StateError('Credential verification failed');
    }
    return ref;
  }

  Future<void> _track(Iterable<String> refs) async {
    if (refs.isEmpty) return;
    final pending = {...?_prefs.getStringList(_pending), ...refs};
    await _prefs.setStringList(_pending, pending.toList()).checked();
  }

  // Preserve references lost to corruption until the user explicitly discards the damaged list.
  Set<String> get _indexed => {...?_prefs.getStringList(_active)};

  Future<void> _index(Iterable<String> refs, {bool discard = false}) async {
    final previous = _indexed;
    final next = {
      if (_issue != null && !discard)
        ...previous.difference(_references.values.toSet()),
      ...refs,
    };
    if (previous.length == next.length && previous.containsAll(next)) return;
    if (next.isEmpty) {
      await _prefs.remove(_active).checked();
    } else {
      await _prefs.setStringList(_active, next.toList()).checked();
    }
  }

  // Only process references explicitly recorded by this app before a write.
  Future<void> _cleanup() async {
    if (_store == null || _blocked || _prefs.containsKey(_journal)) return;
    final pending = _prefs.getStringList(_pending);
    if (pending == null) return;
    final active = {
      ..._indexed,
      ..._references.values,
      _prefs.getString(_recovery),
    };
    try {
      for (final ref in pending) {
        if (!active.contains(ref)) await _store.delete(ref);
      }
      await _prefs.remove(_pending).checked();
    } catch (_) {
      // Deletion is idempotent. Retry after the next complete load.
    }
  }

  Future<void> _initialize() async {
    final rollback = _prefs.getString(_journal);
    if (rollback != null) {
      // A device restore can lose the rollback item. Locked reads throw and leave the marker intact for retry.
      final value = await _store!.read(rollback);
      if (value != null) {
        final record = jsonDecode(value);
        await _restore(record['before'] as Map<String, dynamic>);
      }
      await _prefs.remove(_journal).checked();
    }

    final raw = rawJson;
    final rows = <Channel>[];
    var skipped = 0;
    var total = false;
    List<dynamic> entries = [];
    if (raw != null && raw.isNotEmpty) {
      try {
        entries = jsonDecode(raw) as List;
      } catch (_) {
        total = true;
      }
    }
    for (final entry in entries) {
      Channel channel;
      String? ref;
      try {
        channel = Channel.fromJson(entry as Map<String, dynamic>);
        ref = entry[_reference] as String?;
        if (rows.contains(channel)) throw const FormatException();
      } catch (_) {
        skipped++;
        continue;
      }
      if (channel.isPublic) {
        channel = channel.copyWith(clearApiKey: true);
      } else if (ref != null) {
        final value = await _store!.read(ref);
        if (value == null) {
          channel = channel.copyWith(clearApiKey: true, authError: true);
        } else {
          final data = jsonDecode(value);
          if (data['server'] != channel.serverUrl || data['id'] != channel.id) {
            throw StateError('Credential identity mismatch');
          }
          channel = channel.copyWith(apiKey: data['key'] as String);
          _references[channel] = ref;
        }
      }
      if (!channel.isPublic && (channel.apiKey?.isEmpty ?? true)) {
        channel = channel.copyWith(authError: true, clearApiKey: true);
      }
      rows.add(channel);
    }

    final locator = _prefs.getString(_recovery);
    final legacy = _prefs.getString(_raw);
    if (locator != null || legacy != null || total || skipped > 0) {
      _issue =
          StorageIssue.fromMeta(_channels, _prefs.getString(_meta)) ??
          StorageIssue(
            key: _channels,
            skipped: skipped,
            total: total || legacy != null && rows.isEmpty,
          );
      if (locator != null) {
        final value = await _store!.read(locator);
        if (value != null) _damaged = jsonDecode(value)['raw'] as String;
      }
      if (_damaged == null && (legacy != null || total || skipped > 0)) {
        _damaged = legacy ?? raw;
        final ref = await _stage({'raw': _damaged});
        await _prefs.setString(_meta, jsonEncode(_issue!.toJson())).checked();
        await _prefs.setString(_recovery, ref).checked();
      }
      if (legacy != null) await _prefs.remove(_raw).checked();
    }

    _committed = rows;
    final next = await _prepare(rows);
    if (raw != null && raw != next.json) {
      await _prefs.setString(_channels, next.json).checked();
    }
    await _index(next.refs.values);
    _references = next.refs;
    if (!total && skipped == 0) await _cleanup();
  }

  Future<({String json, Map<Channel, String> refs})> _prepare(
    List<Channel> rows,
  ) async {
    final refs = <Channel, String>{};
    final prior = {for (final c in _committed) c: c};
    final metadata = <Map<String, dynamic>>[];
    for (final c in rows) {
      final row = c.toJson(includeApiKey: false);
      if (!c.isPublic && c.apiKey?.isNotEmpty == true) {
        final existing = prior[c]?.apiKey == c.apiKey ? _references[c] : null;
        final ref =
            existing ??
            await _stage({'server': c.serverUrl, 'id': c.id, 'key': c.apiKey});
        refs[c] = ref;
        row[_reference] = ref;
      }
      metadata.add(row);
    }
    return (json: jsonEncode(metadata), refs: refs);
  }

  Future<void> _restore(Map<String, dynamic> before) async {
    var failed = false;
    for (final entry in before.entries) {
      try {
        final key = entry.key;
        final value = entry.value;
        if (value == null) {
          await _prefs.remove(key).checked();
        } else if (key == _active && value is List) {
          await _prefs.setStringList(key, value.cast<String>()).checked();
        } else if (value is int) {
          await _prefs.setInt(key, value).checked();
        } else {
          await _prefs.setString(key, value as String).checked();
        }
      } catch (_) {
        failed = true;
      }
    }
    if (failed) throw RollbackIncomplete();
  }

  Future<void> saveChannels(List<Channel> channels) => mutate((_) => channels);

  /// Run dependent writes before publishing a new hydrated list. The journal
  /// allows retry after interruption, but UserDefaults is not a durable transaction.
  Future<void> mutate(
    List<Channel> Function(List<Channel>) change, {
    Set<String> dependentKeys = const {},
    Future<void> Function()? write,
    void Function()? reload,
    bool discard = false,
  }) {
    final operation = _tail.then((_) async {
      if (_blocked) throw RollbackIncomplete();
      final rows = change(
        loadChannels(),
      ).map((c) => c.isPublic ? c.copyWith(clearApiKey: true) : c).toList();
      if (rows.toSet().length != rows.length) {
        throw StateError('Duplicate channel');
      }
      final before = {
        for (final key in {
          _channels,
          if (_store != null) _active,
          ...dependentKeys,
        })
          key: _prefs.get(key),
      };
      var started = false;
      String? journal;
      try {
        final next = _store == null ? null : await _prepare(rows);
        if (next != null) {
          await _track(
            _references.values.where((ref) => !next.refs.containsValue(ref)),
          );
          if (discard) {
            await _track([
              ..._indexed,
              if (_prefs.getString(_recovery) case final String ref) ref,
            ]);
          }
          if (write != null) {
            journal = await _stage({'before': before});
            await _prefs.setString(_journal, journal).checked();
          }
        }
        started = true;
        if (next != null) await _index(next.refs.values, discard: discard);
        if (discard) {
          await _prefs.remove(_channels).checked();
        } else {
          await _prefs
              .setString(_channels, next?.json ?? Channel.listToJson(rows))
              .checked();
        }
        await write?.call();
        if (next != null && write != null) {
          await _prefs.remove(_journal).checked();
        }
        if (next != null) {
          _committed = rows;
          _references = next.refs;
        }
        if (discard) {
          _damaged = null;
          _issue = null;
        }
      } catch (_) {
        try {
          if (started) await _restore(before);
          if (journal != null) await _prefs.remove(_journal).checked();
        } catch (_) {
          _blocked = true;
          throw RollbackIncomplete();
        } finally {
          if (started) reload?.call();
        }
        throw StateError('Channel write failed');
      } finally {
        await _cleanup();
      }
    });
    _tail = operation.catchError((Object _) {});
    return operation;
  }

  Future<void> discardCorrupt() => mutate(
    (_) => [],
    discard: true,
    dependentKeys: {_meta, if (_store == null) _raw else _recovery},
    write: () async {
      await _prefs.remove(_meta).checked();
      await _prefs.remove(_store == null ? _raw : _recovery).checked();
    },
  );
}
