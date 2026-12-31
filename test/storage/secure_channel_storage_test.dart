import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:thingviewer/backup/backup_service.dart';
import 'package:thingviewer/backup/import_plan.dart';
import 'package:thingviewer/main.dart' show openChannelStorage;
import 'package:thingviewer/models/channel.dart';
import 'package:thingviewer/models/pinned_field.dart';
import 'package:thingviewer/screens/channel_list/channel_list_notifier.dart';
import 'package:thingviewer/storage/channel_storage.dart';
import 'package:thingviewer/storage/field_settings_storage.dart';
import 'package:thingviewer/storage/pinned_fields_storage.dart';
import 'package:thingviewer/storage/settings_storage.dart';

import 'fake_credentials.dart';

const first = Channel(
  id: 7,
  serverUrl: 'https://test.invalid:8443/path',
  isPublic: false,
  apiKey: 'sentinel-one',
);
final second = first.copyWith(
  serverUrl: 'http://test.invalid:8443/path',
  apiKey: 'sentinel-two',
);

class _Store extends InMemorySharedPreferencesStore {
  _Store() : super.withData({});
  final failures = <String>[];

  @override
  Future<bool> remove(String key) {
    if (failures.isNotEmpty && key == 'flutter.${failures.first}') {
      failures.removeAt(0);
      return Future.value(false);
    }
    return super.remove(key);
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
    if (failures.isNotEmpty && key == 'flutter.${failures.first}') {
      failures.removeAt(0);
      return Future.value(false);
    }
    return super.setValue(valueType, key, value);
  }
}

void main() {
  late _Store platform;
  late SharedPreferences prefs;
  late FakeCredentials credentials;
  Future<ChannelStorage> open() => ChannelStorage.secure(prefs, credentials);
  BackupService backup(ChannelStorage storage) => BackupService(
    storage,
    SettingsStorage(prefs),
    FieldSettingsStorage(prefs),
    PinnedFieldsStorage(prefs),
  );
  void clean() {
    for (final key in prefs.getKeys()) {
      expect(prefs.get(key).toString(), isNot(contains('sentinel')));
    }
  }

  setUp(() async {
    platform = _Store();
    SharedPreferencesStorePlatform.instance = platform;
    SharedPreferences.resetStatic();
    prefs = await SharedPreferences.getInstance();
    credentials = FakeCredentials();
  });

  test(
    'iOS startup only migrates preferences and never runs legacy Android migration',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await prefs.setString('channels', Channel.listToJson([first]));
      credentials.locked = true;
      expect(await openChannelStorage(prefs, credentials: credentials), isNull);
      credentials.locked = false;
      final storage = await openChannelStorage(prefs, credentials: credentials);
      expect(storage!.loadChannels().single.apiKey, first.apiKey);
      expect(prefs.containsKey('migration_v2_done'), isFalse);
      clean();
    },
  );

  test(
    'legacy rows, first quarantine and partial salvage survive restart until discard',
    () async {
      await prefs.setString('channels.corrupt', 'first sentinel');
      await prefs.setString(
        'channels',
        jsonEncode([first.toJson(), 12, second.toJson()]),
      );
      final storage = await open();
      expect(storage.issue?.skipped, 1);
      expect(storage.corruptRaw, 'first sentinel');
      clean();
      final restarted = await open();
      expect(restarted.loadChannels().map((c) => c.apiKey), [
        first.apiKey,
        second.apiKey,
      ]);
      expect(restarted.corruptRaw, storage.corruptRaw);
      await restarted.discardCorrupt();
      expect(credentials.values, isEmpty);
      expect((await open()).issue, isNull);
    },
  );

  test(
    'locked rollback retries, missing rollback keeps current channel data',
    () async {
      final storage = await open();
      await storage.saveChannels([first]);
      await prefs.setString('channels.rollback', 'missing');
      credentials.locked = true;
      await expectLater(open(), throwsStateError);
      expect(prefs.getString('channels.rollback'), 'missing');
      credentials.locked = false;
      final recovered = await open();
      expect(recovered.loadChannels().single.apiKey, first.apiKey);
      expect(prefs.containsKey('channels.rollback'), false);
      await recovered.saveChannels([second]);
      expect((await open()).loadChannels().single.apiKey, second.apiKey);
      clean();
    },
  );

  test(
    'interrupted first save cleans only the staged item when metadata is absent',
    () async {
      credentials.values.addAll({'staged': 'incomplete', 'unrelated': 'other'});
      await prefs.setStringList('channels.activeRefs', ['staged']);
      await prefs.setStringList('channels.pending', ['staged']);
      expect((await open()).loadChannels(), isEmpty);
      expect(credentials.values, {'unrelated': 'other'});
      expect(prefs.containsKey('channels.activeRefs'), false);
    },
  );

  for (final total in [true, false]) {
    test(
      'discard removes indexed keys after damage (total: $total) and restart',
      () async {
        final storage = await open();
        await storage.saveChannels([first, second]);
        final refs = credentials.values.keys.toSet();
        credentials.values['unrelated'] = 'other';
        final rows = jsonDecode(storage.rawJson!);
        await prefs.setString(
          'channels',
          total ? 'damaged' : jsonEncode([rows.first, 7]),
        );
        final damaged = await open();
        expect(damaged.issue?.total, total);
        expect(damaged.loadChannels(), total ? [] : [first]);
        final restarted = await open();
        expect(credentials.values.keys, containsAll(refs));
        platform.failures.add('channels.recovery');
        await expectLater(restarted.discardCorrupt(), throwsStateError);
        expect(credentials.values.keys, containsAll(refs));
        await (await open()).discardCorrupt();
        expect(credentials.values, {'unrelated': 'other'});
        expect(prefs.containsKey('channels.activeRefs'), false);
        clean();
      },
    );
  }

  test('unreadable raw data stays protected across restarts', () async {
    await prefs.setString('channels', 'sentinel{');
    expect((await open()).issue?.total, true);
    clean();
    expect((await open()).corruptRaw, 'sentinel{');
  });

  test(
    'migration retries failed metadata commit without losing legacy data',
    () async {
      final raw = Channel.listToJson([first]);
      await prefs.setString('channels', raw);
      platform.failures.add('channels');
      await expectLater(open(), throwsStateError);
      expect(prefs.getString('channels'), raw);
      expect((await open()).loadChannels().single.apiKey, first.apiKey);
      expect(credentials.values, hasLength(1));
      clean();
    },
  );

  test(
    'locked reads leave data intact, missing credentials require re-entry',
    () async {
      final storage = await open();
      await storage.saveChannels([first]);
      final original = storage.rawJson;
      credentials.locked = true;
      await expectLater(open(), throwsStateError);
      expect(storage.rawJson, original);
      credentials.locked = false;
      credentials.values.clear();
      final missing = await open();
      expect(missing.loadChannels().single.authError, true);
      await expectLater(
        backup(missing).export(),
        throwsA(isA<BackupException>()),
      );
      clean();
    },
  );

  test('identity mismatch never hydrates a different server', () async {
    final storage = await open();
    await storage.saveChannels([first]);
    await prefs.setString(
      'channels',
      storage.rawJson!.replaceFirst(first.serverUrl, second.serverUrl),
    );
    await expectLater(open(), throwsStateError);
    expect(credentials.values, hasLength(1));
  });

  test(
    'queued rotation, reorder, stale refresh, conversion, deletion and cleanup retry',
    () async {
      final storage = await open();
      final notifier = ChannelListNotifier(storage);
      await Future.wait([
        notifier.addChannel(first),
        notifier.addChannel(second),
      ]);
      final refs = credentials.values.keys.toSet();
      await notifier.reorderChannels(0, 1);
      expect(credentials.values.keys.toSet(), refs);
      final rotated = first.copyWith(apiKey: 'sentinel-new');
      await Future.wait([
        notifier.replaceChannel(first, rotated),
        notifier.updateChannel(first),
      ]);
      expect((await open()).loadChannels().last.apiKey, rotated.apiKey);
      await notifier.replaceChannel(rotated, rotated.copyWith(isPublic: true));
      expect(credentials.values, hasLength(1));
      credentials.failDelete = true;
      await notifier.removeChannel(second);
      await notifier.updateChannel(second);
      credentials.failDelete = false;
      expect((await open()).loadChannels().single.apiKey, isNull);
      expect(credentials.values, isEmpty);
      clean();
    },
  );

  test(
    'Android backup restores private channels and settings on iOS',
    () async {
      final android = ChannelStorage(prefs);
      await android.saveChannels([first, second]);
      await SettingsStorage(prefs).saveDateFormat('yyyy-MM-dd');
      final file = await backup(android).export();
      await prefs.clear();

      final ios = await open();
      final service = backup(ios);
      final contents = service.parse(file);
      await service.applyImport(
        contents,
        ImportSelection(
          channels: contents.channels!.toSet(),
          fieldChartSettingsKeys: {},
          pinnedFields: {},
          settingKeys: {BackupSettingKey.dateFormat},
        ),
      );

      final restored = (await open()).loadChannels();
      expect(restored, [first, second]);
      expect(restored.map((c) => c.apiKey), [first.apiKey, second.apiKey]);
      expect(SettingsStorage(prefs).dateFormat, 'yyyy-MM-dd');
      clean();
    },
  );

  test(
    'keyless merge ignores references and matches only the exact identity',
    () async {
      final storage = await open();
      final service = backup(storage);
      await storage.saveChannels([first, second]);
      final full = await service.export();
      expect(full, contains('sentinel-one'));
      expect(full, isNot(contains('credentialRef')));
      final keyless = await service.export(
        mode: BackupExportMode.withoutApiKeys,
      );
      expect(keyless, isNot(contains('sentinel')));
      expect(keyless, isNot(contains('credentialRef')));
      final data = jsonDecode(keyless);
      data['channels'][1]['credentialRef'] = credentials.values.keys.first;
      data['channels'][1]['apiKey'] = 'sentinel-injected';
      await storage.saveChannels([first]);
      final contents = service.parse(jsonEncode(data));
      expect(service.planImport(contents).channels.map((d) => d.needsApiKey), [
        false,
        true,
      ]);
      await service.applyImport(
        contents,
        ImportSelection(
          channels: contents.channels!.toSet(),
          fieldChartSettingsKeys: {},
          pinnedFields: {},
          settingKeys: {},
        ),
      );
      expect((await open()).loadChannels().map((c) => c.apiKey), [
        first.apiKey,
        null,
      ]);
      final restore = service.parse(full);
      await service.applyImport(
        restore,
        ImportSelection(
          channels: {restore.channels!.last},
          fieldChartSettingsKeys: {},
          pinnedFields: {},
          settingKeys: {},
        ),
      );
      expect((await open()).loadChannels().last.apiKey, second.apiKey);
      clean();
    },
  );

  for (final failure in [
    'channels.activeRefs',
    'channels',
    'themeMode',
    'fieldChartSettings',
    'pinnedFields',
    'rollback',
  ]) {
    test(
      'import restores prior keys and settings after $failure failure',
      () async {
        final storage = await open();
        await storage.saveChannels([first]);
        await prefs.setInt('themeMode', 1);
        final updated = first.copyWith(apiKey: 'sentinel-replaced');
        final contents = BackupContents(
          channels: [updated],
          settings: {'themeMode': 2},
          fieldChartSettings: {},
        );
        platform.failures.addAll(
          failure == 'rollback' ? ['pinnedFields', 'channels'] : [failure],
        );
        await expectLater(
          backup(storage).applyImport(
            contents,
            ImportSelection(
              channels: {updated},
              fieldChartSettingsKeys: {},
              pinnedFields: {},
              settingKeys: {BackupSettingKey.themeMode},
            ),
          ),
          throwsA(
            isA<BackupException>().having(
              (e) => e.type,
              'type',
              failure == 'rollback'
                  ? BackupErrorType.rollback
                  : BackupErrorType.malformed,
            ),
          ),
        );
        expect(storage.loadChannels().single.apiKey, first.apiKey);
        await prefs.reload();
        expect((await open()).loadChannels().single.apiKey, first.apiKey);
        expect(prefs.getInt('themeMode'), 1);
        expect(credentials.values, hasLength(1));
        clean();
      },
    );
  }

  test(
    'identity edit rolls pins and keys back together before a successful retry',
    () async {
      final storage = await open();
      await storage.saveChannels([first]);
      final notifier = ChannelListNotifier(storage);
      final pins = PinnedFieldsStorage(prefs);
      await pins.mergeJson([
        PinnedField(
          serverUrl: first.serverUrl,
          channelId: first.id,
          fieldId: 1,
        ).toJson(),
      ]);
      final before = pins.exportJson();
      Future<bool> edit() => notifier.replaceChannel(
        first,
        second,
        write: () => pins.migrateChannel(first, second),
        reload: pins.reload,
      );
      platform.failures.add('pinnedFields');
      expect(await edit(), false);
      expect(pins.exportJson(), before);
      expect((await open()).loadChannels().single.apiKey, first.apiKey);
      expect(await edit(), true);
      expect(pins.exportJson().single['serverUrl'], second.serverUrl);
      expect((await open()).loadChannels().single.apiKey, second.apiKey);
      expect(credentials.values, hasLength(1));
      clean();
    },
  );

  test(
    'selective full import removes only absent identities and leaves unselected keys alone',
    () async {
      final storage = await open();
      await storage.saveChannels([first, second, first.copyWith(id: 8)]);
      final rotated = first.copyWith(apiKey: 'sentinel-new');
      final contents = BackupContents(
        channels: [
          rotated,
          second.copyWith(apiKey: 'sentinel-unused'),
        ],
      );
      await backup(storage).applyImport(
        contents,
        ImportSelection(
          channels: {rotated},
          fieldChartSettingsKeys: {},
          pinnedFields: {},
          settingKeys: {},
          removeChannelsNotInBackup: true,
        ),
      );
      expect((await open()).loadChannels().map((c) => c.apiKey), [
        rotated.apiKey,
        second.apiKey,
      ]);
      expect(credentials.values, hasLength(2));
      clean();
    },
  );

  test('blocks URL credentials even in orphan pins', () async {
    final storage = await open();
    await PinnedFieldsStorage(prefs).mergeJson([
      const PinnedField(
        serverUrl: 'https://test.invalid?API_key=sentinel',
        channelId: 7,
        fieldId: 1,
      ).toJson(),
    ]);
    await expectLater(
      backup(storage).export(mode: BackupExportMode.withoutApiKeys),
      throwsA(isA<BackupException>()),
    );
  });
}
