import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:thingviewer/api/thingspeak_api.dart';
import 'package:thingviewer/models/channel.dart';
import 'package:thingviewer/models/field.dart';
import 'package:thingviewer/screens/channel_detail/channel_detail_notifier.dart';
import 'package:thingviewer/screens/channel_list/pinned_notifier.dart';
import 'package:thingviewer/storage/channel_snapshot_storage.dart';
import 'package:thingviewer/storage/pinned_fields_storage.dart';

import 'channel_detail_notifier_test.mocks.dart';

class _FailingCache extends InMemorySharedPreferencesStore {
  _FailingCache() : super.withData({});

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
    if (key == 'flutter.channelSnapshots') return Future.value(false);
    return super.setValue(valueType, key, value);
  }
}

void main() {
  const channel = Channel(
    id: 1,
    serverUrl: 'https://example.invalid',
    isPublic: true,
  );
  late SharedPreferences prefs;
  late ChannelSnapshotStorage snapshots;
  late MockThingSpeakApi api;

  setUp(() async {
    SharedPreferencesStorePlatform.instance = _FailingCache();
    SharedPreferences.resetStatic();
    prefs = await SharedPreferences.getInstance();
    snapshots = ChannelSnapshotStorage(prefs);
    api = MockThingSpeakApi();
    when(api.readChannel(any)).thenAnswer((_) async => channel);
    when(api.readFeed(any, any)).thenAnswer(
      (_) async => FeedData(
        fields: [
          Field(
            id: 1,
            label: 'Temp',
            values: [FieldValue(createdAt: DateTime(2024), value: 17)],
          ),
        ],
        statuses: [],
      ),
    );
  });

  test('a failed cache write still publishes detail readings', () async {
    final detail = ChannelDetailNotifier(api, snapshots, channel);
    addTearDown(detail.dispose);
    await Future<void>.delayed(Duration.zero);
    expect((detail.state as ChannelDetailLoaded).fields.single.lastValue, 17);
    await expectLater(
      snapshots.migrateChannel(channel, channel.copyWith(id: 2)),
      throwsStateError,
    );
  });

  test(
    'a failed cache write still publishes pins and keeps deletion strict',
    () async {
      final pins = PinnedFieldsStorage(prefs);
      await pins.toggle(channel, 1);
      final dashboard = PinnedNotifier(api, pins, snapshots, [channel]);
      addTearDown(dashboard.dispose);
      await Future<void>.delayed(Duration.zero);
      expect(dashboard.entries.single.state, isA<PinnedEntryValue>());
      expect(dashboard.entries.single.snapshot?.value, 17);
      await expectLater(snapshots.remove(channel), throwsStateError);
    },
  );
}
