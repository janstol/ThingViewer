import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thingviewer/models/channel.dart';
import 'package:thingviewer/storage/channel_storage.dart';

const _channel = Channel(
  id: 1,
  serverUrl: 'https://api.thingspeak.com',
  isPublic: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('loadChannels returns an empty list when nothing is saved', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = ChannelStorage(await SharedPreferences.getInstance());

    expect(storage.loadChannels(), isEmpty);
    expect(storage.issue, isNull);
  });

  test('saveChannels persists channels retrievable by loadChannels', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = ChannelStorage(await SharedPreferences.getInstance());

    await storage.saveChannels([_channel]);

    expect(storage.loadChannels(), [_channel]);
  });

  test(
    'legacy duplicates keep the first row and allow unrelated edits',
    () async {
      final other = _channel.copyWith(serverUrl: 'https://other.invalid');
      SharedPreferences.setMockInitialValues({
        'channels': Channel.listToJson([
          _channel,
          _channel.copyWith(name: 'duplicate'),
          other,
        ]),
      });
      final storage = ChannelStorage(await SharedPreferences.getInstance());
      expect(storage.loadChannels(), [_channel, other]);
      await storage.mutate(
        (rows) => rows..[1] = other.copyWith(name: 'edited'),
      );
      expect(Channel.listFromJson(storage.rawJson!).map((c) => c.name), [
        null,
        'edited',
      ]);
      await expectLater(
        storage.mutate((rows) => rows..add(_channel)),
        throwsStateError,
      );
    },
  );

  test('duplicate keys stay scoped to the exact private channel', () async {
    final missing = _channel.copyWith(isPublic: false, apiKey: '');
    final keyed = missing.copyWith(apiKey: 'fixture');
    final otherServer = missing.copyWith(serverUrl: 'https://other.invalid');
    final otherId = missing.copyWith(id: 2);
    SharedPreferences.setMockInitialValues({
      'channels': Channel.listToJson([
        otherServer,
        otherId,
        missing,
        keyed,
        missing,
        keyed,
      ]),
    });
    final storage = ChannelStorage(await SharedPreferences.getInstance());

    final rows = storage.loadChannels();
    expect(rows, [otherServer, otherId, missing]);
    expect(rows.map((c) => c.apiKey), ['', '', 'fixture']);
    expect(storage.issue, isNull);
  });

  test('conflicting private keys remain recoverable after a write', () async {
    final first = _channel.copyWith(isPublic: false, apiKey: 'first');
    final raw = Channel.listToJson([first, first.copyWith(apiKey: 'second')]);
    SharedPreferences.setMockInitialValues({'channels': raw});
    final prefs = await SharedPreferences.getInstance();
    final storage = ChannelStorage(prefs);

    await storage.mutate((rows) => rows..add(_channel.copyWith(id: 2)));
    final reopened = ChannelStorage(prefs);
    expect(reopened.loadChannels().first.apiKey, 'first');
    expect(reopened.issue?.skipped, 1);
    expect(reopened.corruptRaw, raw);
  });

  test('a public row never inherits a private duplicate key', () async {
    final raw = Channel.listToJson([
      _channel,
      _channel.copyWith(isPublic: false, apiKey: 'fixture'),
    ]);
    SharedPreferences.setMockInitialValues({'channels': raw});
    final storage = ChannelStorage(await SharedPreferences.getInstance());

    final row = storage.loadChannels().single;
    expect(row.isPublic, isTrue);
    expect(row.apiKey, isNull);
    expect(storage.corruptRaw, raw);
  });

  group('a corrupt blob', () {
    test('yields an empty list and reports a total issue', () async {
      SharedPreferences.setMockInitialValues({'channels': 'not json'});
      final storage = ChannelStorage(await SharedPreferences.getInstance());

      final outcome = storage.load();

      expect(outcome.value, isEmpty);
      expect(outcome.issue?.total, isTrue);
      expect(storage.issue?.total, isTrue);
    });

    test('is preserved via corruptRaw', () async {
      SharedPreferences.setMockInitialValues({'channels': 'not json'});
      final storage = ChannelStorage(await SharedPreferences.getInstance());
      storage.load();

      expect(storage.corruptRaw, 'not json');
    });

    test('survives a later saveChannels call', () async {
      SharedPreferences.setMockInitialValues({'channels': 'not json'});
      final storage = ChannelStorage(await SharedPreferences.getInstance());
      storage.load();

      await storage.saveChannels([_channel]);

      expect(storage.corruptRaw, 'not json');
      expect(storage.loadChannels(), [_channel]);
    });

    test('discardCorrupt clears the quarantine and the issue', () async {
      SharedPreferences.setMockInitialValues({'channels': 'not json'});
      final storage = ChannelStorage(await SharedPreferences.getInstance());
      storage.load();

      await storage.discardCorrupt();

      expect(storage.corruptRaw, isNull);
      expect(storage.issue, isNull);
      expect(storage.loadChannels(), isEmpty);
    });
  });
}
