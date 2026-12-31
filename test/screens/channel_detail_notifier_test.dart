import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thingviewer/api/thingspeak_api.dart';
import 'package:thingviewer/models/channel.dart';
import 'package:thingviewer/models/channel_settings.dart';
import 'package:thingviewer/models/channel_snapshot.dart';
import 'package:thingviewer/models/channel_status.dart';
import 'package:thingviewer/models/field.dart';
import 'package:thingviewer/screens/channel_detail/channel_detail_notifier.dart';
import 'package:thingviewer/storage/channel_snapshot_storage.dart';

import 'channel_detail_notifier_test.mocks.dart';

@GenerateMocks([ThingSpeakApi])
void main() {
  late MockThingSpeakApi mockApi;
  late ChannelSnapshotStorage storage;

  const channel = Channel(
    id: 1,
    serverUrl: 'https://api.thingspeak.com',
    isPublic: true,
  );

  final enrichedChannel = channel.copyWith(name: 'My Channel', fieldCount: 2);

  final fields = [
    Field(
      id: 1,
      label: 'Temp',
      values: [FieldValue(createdAt: DateTime(2024), value: 23.5)],
    ),
    Field(
      id: 2,
      label: 'Humidity',
      values: [FieldValue(createdAt: DateTime(2024), value: 60.0)],
    ),
  ];

  setUp(() async {
    mockApi = MockThingSpeakApi();
    SharedPreferences.setMockInitialValues({});
    storage = ChannelSnapshotStorage(await SharedPreferences.getInstance());
  });

  group('load', () {
    test('is ChannelDetailLoaded on success', () async {
      when(mockApi.readChannel(any)).thenAnswer((_) async => enrichedChannel);
      when(
        mockApi.readFeed(any, any),
      ).thenAnswer((_) async => FeedData(fields: fields, statuses: []));

      final notifier = ChannelDetailNotifier(mockApi, storage, channel);
      // Constructor calls load(); wait for it to settle.
      await Future<void>.delayed(Duration.zero);

      expect(notifier.state, isA<ChannelDetailLoaded>());
      final loaded = notifier.state as ChannelDetailLoaded;
      expect(loaded.channel.name, 'My Channel');
      expect(loaded.fields.length, 2);
      notifier.dispose();
    });

    test('is ChannelDetailEmpty when all fields have no values', () async {
      final emptyFields = [
        const Field(id: 1, label: 'Temp'),
        const Field(id: 2, label: 'Humidity'),
      ];
      when(mockApi.readChannel(any)).thenAnswer((_) async => enrichedChannel);
      when(
        mockApi.readFeed(any, any),
      ).thenAnswer((_) async => FeedData(fields: emptyFields, statuses: []));
      when(mockApi.readLastFieldEntry(any, any)).thenAnswer((_) async => null);

      final notifier = ChannelDetailNotifier(mockApi, storage, channel);
      await Future<void>.delayed(Duration.zero);

      expect(notifier.state, isA<ChannelDetailEmpty>());
      notifier.dispose();
    });

    test('is ChannelDetailError when readChannel fails', () async {
      when(
        mockApi.readChannel(any),
      ).thenThrow(const ApiException(ApiErrorCode.network));

      final notifier = ChannelDetailNotifier(mockApi, storage, channel);
      await Future<void>.delayed(Duration.zero);

      expect(notifier.state, isA<ChannelDetailError>());
      final error = notifier.state as ChannelDetailError;
      expect(error.errorCode, ApiErrorCode.network);
      notifier.dispose();
    });

    test('is ChannelDetailError when the response cannot be parsed', () async {
      when(
        mockApi.readChannel(any),
      ).thenThrow(const ApiException(ApiErrorCode.invalidResponse));

      final notifier = ChannelDetailNotifier(mockApi, storage, channel);
      await Future<void>.delayed(Duration.zero);

      expect(notifier.state, isA<ChannelDetailError>());
      final error = notifier.state as ChannelDetailError;
      expect(error.errorCode, ApiErrorCode.invalidResponse);
      notifier.dispose();
    });

    test(
      'is ChannelDetailError when readFeed fails after readChannel succeeds',
      () async {
        when(mockApi.readChannel(any)).thenAnswer((_) async => enrichedChannel);
        when(
          mockApi.readFeed(any, any),
        ).thenThrow(const ApiException(ApiErrorCode.credentials));

        final notifier = ChannelDetailNotifier(mockApi, storage, channel);
        await Future<void>.delayed(Duration.zero);

        expect(notifier.state, isA<ChannelDetailError>());
        final error = notifier.state as ChannelDetailError;
        expect(error.errorCode, ApiErrorCode.credentials);
        // Channel reference should be the original (not enriched), since
        // _channel = updated only runs after readFeed succeeds.
        expect(error.channel.name, isNull);
        notifier.dispose();
      },
    );

    test('requests 100 results, not just the latest entry, so a field with no '
        'value in the newest entry is not dropped', () async {
      when(mockApi.readChannel(any)).thenAnswer((_) async => enrichedChannel);
      when(
        mockApi.readFeed(any, any),
      ).thenAnswer((_) async => FeedData(fields: fields, statuses: []));

      final notifier = ChannelDetailNotifier(mockApi, storage, channel);
      await Future<void>.delayed(Duration.zero);

      final captured = verify(mockApi.readFeed(any, captureAny)).captured;
      final params = captured.single as ApiParameters;
      expect(params.results, 100);
      expect(params.status, true);
      notifier.dispose();
    });

    test('carries statuses through to ChannelDetailLoaded', () async {
      final statuses = [
        ChannelStatus(createdAt: DateTime(2024), message: 'BU_10:06:39'),
      ];
      when(mockApi.readChannel(any)).thenAnswer((_) async => enrichedChannel);
      when(
        mockApi.readFeed(any, any),
      ).thenAnswer((_) async => FeedData(fields: fields, statuses: statuses));

      final notifier = ChannelDetailNotifier(mockApi, storage, channel);
      await Future<void>.delayed(Duration.zero);

      final loaded = notifier.state as ChannelDetailLoaded;
      expect(loaded.statuses, statuses);
      notifier.dispose();
    });

    test('carries statuses through to ChannelDetailEmpty', () async {
      final statuses = [
        ChannelStatus(createdAt: DateTime(2024), message: 'BU_10:06:39'),
      ];
      final emptyFields = [const Field(id: 1, label: 'Temp')];
      when(mockApi.readChannel(any)).thenAnswer((_) async => enrichedChannel);
      when(mockApi.readFeed(any, any)).thenAnswer(
        (_) async => FeedData(fields: emptyFields, statuses: statuses),
      );
      when(mockApi.readLastFieldEntry(any, any)).thenAnswer((_) async => null);

      final notifier = ChannelDetailNotifier(mockApi, storage, channel);
      await Future<void>.delayed(Duration.zero);

      final empty = notifier.state as ChannelDetailEmpty;
      expect(empty.statuses, statuses);
      notifier.dispose();
    });

    test(
      'reports authError: true through onChannelUpdated on a credentials failure',
      () async {
        when(
          mockApi.readChannel(any),
        ).thenThrow(const ApiException(ApiErrorCode.credentials));
        Channel? reported;

        final notifier = ChannelDetailNotifier(
          mockApi,
          storage,
          channel,
          onChannelUpdated: (c) => reported = c,
        );
        await Future<void>.delayed(Duration.zero);

        expect(reported?.authError, isTrue);
        final error = notifier.state as ChannelDetailError;
        expect(error.channel.authError, isTrue);
        notifier.dispose();
      },
    );

    test(
      'reports authError: false through onChannelUpdated once a load succeeds',
      () async {
        when(
          mockApi.readChannel(any),
        ).thenThrow(const ApiException(ApiErrorCode.credentials));
        Channel? reported;

        final notifier = ChannelDetailNotifier(
          mockApi,
          storage,
          channel,
          onChannelUpdated: (c) => reported = c,
        );
        await Future<void>.delayed(Duration.zero);
        expect(reported?.authError, isTrue);

        when(mockApi.readChannel(any)).thenAnswer((_) async => enrichedChannel);
        when(
          mockApi.readFeed(any, any),
        ).thenAnswer((_) async => FeedData(fields: fields, statuses: []));
        await notifier.load();

        expect(reported?.authError, isFalse);
        notifier.dispose();
      },
    );

    test('does not call readLastFieldEntry when no field is empty', () async {
      when(mockApi.readChannel(any)).thenAnswer((_) async => enrichedChannel);
      when(
        mockApi.readFeed(any, any),
      ).thenAnswer((_) async => FeedData(fields: fields, statuses: []));

      final notifier = ChannelDetailNotifier(mockApi, storage, channel);
      await Future<void>.delayed(Duration.zero);

      verifyNever(mockApi.readLastFieldEntry(any, any));
      notifier.dispose();
    });

    test(
      'recovers a sparse field via readLastFieldEntry and keeps id order',
      () async {
        final sparseFields = [
          Field(
            id: 1,
            label: 'Temp',
            values: [FieldValue(createdAt: DateTime(2024), value: 23.5)],
          ),
          const Field(id: 2, label: 'Humidity'),
        ];
        when(mockApi.readChannel(any)).thenAnswer((_) async => enrichedChannel);
        when(
          mockApi.readFeed(any, any),
        ).thenAnswer((_) async => FeedData(fields: sparseFields, statuses: []));
        final recovered = FieldValue(createdAt: DateTime(2023), value: 60.0);
        when(
          mockApi.readLastFieldEntry(any, 2),
        ).thenAnswer((_) async => recovered);

        final notifier = ChannelDetailNotifier(mockApi, storage, channel);
        await Future<void>.delayed(Duration.zero);

        expect(notifier.state, isA<ChannelDetailLoaded>());
        final loaded = notifier.state as ChannelDetailLoaded;
        expect(loaded.fields.map((f) => f.id).toList(), [1, 2]);
        expect(loaded.fields[1].lastValue, 60.0);
        expect(loaded.fields[1].label, 'Humidity');
        notifier.dispose();
      },
    );

    test(
      'a field whose readLastFieldEntry returns null stays filtered out',
      () async {
        final sparseFields = [
          Field(
            id: 1,
            label: 'Temp',
            values: [FieldValue(createdAt: DateTime(2024), value: 23.5)],
          ),
          const Field(id: 2, label: 'Humidity'),
        ];
        when(mockApi.readChannel(any)).thenAnswer((_) async => enrichedChannel);
        when(
          mockApi.readFeed(any, any),
        ).thenAnswer((_) async => FeedData(fields: sparseFields, statuses: []));
        when(mockApi.readLastFieldEntry(any, 2)).thenAnswer((_) async => null);

        final notifier = ChannelDetailNotifier(mockApi, storage, channel);
        await Future<void>.delayed(Duration.zero);

        expect(notifier.state, isA<ChannelDetailLoaded>());
        final loaded = notifier.state as ChannelDetailLoaded;
        expect(loaded.fields.map((f) => f.id).toList(), [1]);
        notifier.dispose();
      },
    );

    test(
      'an all-sparse channel that recovers at least one value yields Loaded',
      () async {
        final emptyFields = [
          const Field(id: 1, label: 'Temp'),
          const Field(id: 2, label: 'Humidity'),
        ];
        when(mockApi.readChannel(any)).thenAnswer((_) async => enrichedChannel);
        when(
          mockApi.readFeed(any, any),
        ).thenAnswer((_) async => FeedData(fields: emptyFields, statuses: []));
        when(mockApi.readLastFieldEntry(any, 1)).thenAnswer((_) async => null);
        when(mockApi.readLastFieldEntry(any, 2)).thenAnswer(
          (_) async => FieldValue(createdAt: DateTime(2023), value: 5.0),
        );

        final notifier = ChannelDetailNotifier(mockApi, storage, channel);
        await Future<void>.delayed(Duration.zero);

        expect(notifier.state, isA<ChannelDetailLoaded>());
        final loaded = notifier.state as ChannelDetailLoaded;
        expect(loaded.fields.map((f) => f.id).toList(), [2]);
        notifier.dispose();
      },
    );

    test(
      'an all-sparse-and-unrecoverable channel still yields Empty',
      () async {
        final emptyFields = [
          const Field(id: 1, label: 'Temp'),
          const Field(id: 2, label: 'Humidity'),
        ];
        when(mockApi.readChannel(any)).thenAnswer((_) async => enrichedChannel);
        when(
          mockApi.readFeed(any, any),
        ).thenAnswer((_) async => FeedData(fields: emptyFields, statuses: []));
        when(
          mockApi.readLastFieldEntry(any, any),
        ).thenAnswer((_) async => null);

        final notifier = ChannelDetailNotifier(mockApi, storage, channel);
        await Future<void>.delayed(Duration.zero);

        expect(notifier.state, isA<ChannelDetailEmpty>());
        notifier.dispose();
      },
    );

    test('does not call notifyListeners after dispose', () async {
      when(mockApi.readChannel(any)).thenAnswer((_) async => enrichedChannel);
      when(
        mockApi.readFeed(any, any),
      ).thenAnswer((_) async => FeedData(fields: fields, statuses: []));

      final notifier = ChannelDetailNotifier(mockApi, storage, channel);
      // Dispose before the async load completes.
      notifier.dispose();

      // If notifyListeners() is incorrectly called on a disposed notifier,
      // Flutter throws in debug mode. Awaiting here would surface that.
      await Future<void>.delayed(Duration.zero);
      // Reaching here without exception means the guard works.
    });
  });

  group('cache', () {
    test(
      'paints cached values immediately, before the fetch resolves',
      () async {
        await storage.save(
          channel,
          ChannelSnapshot(
            fields: [
              FieldSnapshot(
                id: 1,
                label: 'Temp',
                value: 23.5,
                valueAt: DateTime(2024),
              ),
            ],
            fetchedAt: DateTime(2024, 1, 2),
          ),
        );
        final channelCompleter = Completer<Channel>();
        when(
          mockApi.readChannel(any),
        ).thenAnswer((_) => channelCompleter.future);
        when(
          mockApi.readFeed(any, any),
        ).thenAnswer((_) async => FeedData(fields: fields, statuses: []));

        final notifier = ChannelDetailNotifier(mockApi, storage, channel);

        expect(notifier.state, isA<ChannelDetailLoaded>());
        final loaded = notifier.state as ChannelDetailLoaded;
        expect(loaded.cachedAt, DateTime(2024, 1, 2));
        expect(loaded.refreshing, isTrue);
        expect(loaded.fields.single.lastValue, 23.5);

        channelCompleter.complete(enrichedChannel);
        await Future<void>.delayed(Duration.zero);
        notifier.dispose();
      },
    );

    test('clears cache flags once the fetch succeeds', () async {
      await storage.save(
        channel,
        ChannelSnapshot(
          fields: [
            FieldSnapshot(
              id: 1,
              label: 'Temp',
              value: 1,
              valueAt: DateTime(2024),
            ),
          ],
          fetchedAt: DateTime(2024),
        ),
      );
      when(mockApi.readChannel(any)).thenAnswer((_) async => enrichedChannel);
      when(
        mockApi.readFeed(any, any),
      ).thenAnswer((_) async => FeedData(fields: fields, statuses: []));

      final notifier = ChannelDetailNotifier(mockApi, storage, channel);
      await Future<void>.delayed(Duration.zero);

      final loaded = notifier.state as ChannelDetailLoaded;
      expect(loaded.cachedAt, isNull);
      expect(loaded.refreshing, isFalse);
      expect(loaded.refreshError, isNull);
      notifier.dispose();
    });

    test('persists a snapshot on a successful fetch', () async {
      when(mockApi.readChannel(any)).thenAnswer((_) async => enrichedChannel);
      when(
        mockApi.readFeed(any, any),
      ).thenAnswer((_) async => FeedData(fields: fields, statuses: []));

      final notifier = ChannelDetailNotifier(mockApi, storage, channel);
      await Future<void>.delayed(Duration.zero);

      final saved = storage.snapshotFor(channel);
      expect(saved, isNotNull);
      expect(saved!.fields.map((f) => f.id).toList(), [1, 2]);
      expect(saved.fields.first.value, 23.5);
      notifier.dispose();
    });

    test(
      'keeps cached values on screen with refreshError when the fetch fails',
      () async {
        await storage.save(
          channel,
          ChannelSnapshot(
            fields: [
              FieldSnapshot(
                id: 1,
                label: 'Temp',
                value: 23.5,
                valueAt: DateTime(2024),
              ),
            ],
            fetchedAt: DateTime(2024, 1, 2),
          ),
        );
        when(
          mockApi.readChannel(any),
        ).thenThrow(const ApiException(ApiErrorCode.network));

        final notifier = ChannelDetailNotifier(mockApi, storage, channel);
        await Future<void>.delayed(Duration.zero);

        expect(notifier.state, isA<ChannelDetailLoaded>());
        final loaded = notifier.state as ChannelDetailLoaded;
        expect(loaded.fields.single.lastValue, 23.5);
        expect(loaded.refreshing, isFalse);
        expect(loaded.refreshError, ApiErrorCode.network);
        expect(loaded.channel.authError, isFalse);
        expect(loaded.cachedAt, isNotNull);
        notifier.dispose();
      },
    );
  });
  group('updateSettings', () {
    const settings = ChannelSettings(rememberRange: true);

    test('updates the loaded channel and reports it', () async {
      when(mockApi.readChannel(any)).thenAnswer((_) async => enrichedChannel);
      when(
        mockApi.readFeed(any, any),
      ).thenAnswer((_) async => FeedData(fields: fields, statuses: []));
      final reported = <Channel>[];
      final notifier = ChannelDetailNotifier(
        mockApi,
        storage,
        channel,
        onChannelUpdated: reported.add,
      );
      await Future<void>.delayed(Duration.zero);

      notifier.updateSettings(settings);

      final loaded = notifier.state as ChannelDetailLoaded;
      expect(loaded.channel.settings, settings);
      expect(loaded.channel.name, 'My Channel');
      expect(reported.last.settings, settings);
      notifier.dispose();
    });

    test('survive a fetch that was in flight when they changed', () async {
      final pending = Completer<Channel>();
      when(mockApi.readChannel(any)).thenAnswer((_) => pending.future);
      when(
        mockApi.readFeed(any, any),
      ).thenAnswer((_) async => FeedData(fields: fields, statuses: []));
      final reported = <Channel>[];
      final notifier = ChannelDetailNotifier(
        mockApi,
        storage,
        channel,
        onChannelUpdated: reported.add,
      );

      notifier.updateSettings(settings);
      pending.complete(enrichedChannel);
      await Future<void>.delayed(Duration.zero);

      final loaded = notifier.state as ChannelDetailLoaded;
      expect(loaded.channel.settings, settings);
      expect(reported.last.settings, settings);
      notifier.dispose();
    });
  });

  group('superseded requests', () {
    List<Field> fieldsWithValue(double value) => [
      Field(
        id: 1,
        label: 'Temp',
        values: [FieldValue(createdAt: DateTime(2024), value: value)],
      ),
    ];

    test(
      'setChannel during an in-flight fetch drops the old response',
      () async {
        final edited = channel.copyWith(isPublic: false, apiKey: 'edited-key');
        final oldChannel = Completer<Channel>();
        when(mockApi.readChannel(any)).thenAnswer((inv) {
          final c = inv.positionalArguments.first as Channel;
          return c.apiKey == null
              ? oldChannel.future
              : Future.value(enrichedChannel.copyWith(name: 'Edited'));
        });
        when(mockApi.readFeed(any, any)).thenAnswer((inv) async {
          final c = inv.positionalArguments.first as Channel;
          return FeedData(
            fields: fieldsWithValue(c.apiKey == null ? 1.0 : 2.0),
            statuses: [],
          );
        });
        final reported = <Channel>[];

        final notifier = ChannelDetailNotifier(
          mockApi,
          storage,
          channel,
          onChannelUpdated: reported.add,
        );
        await notifier.setChannel(edited);
        expect((notifier.state as ChannelDetailLoaded).channel.name, 'Edited');

        oldChannel.complete(enrichedChannel);
        await Future<void>.delayed(Duration.zero);

        final loaded = notifier.state as ChannelDetailLoaded;
        expect(loaded.channel.name, 'Edited');
        expect(loaded.fields.single.lastValue, 2.0);
        expect(reported.map((c) => c.name).toList(), ['Edited']);
        expect(storage.snapshotFor(channel)!.fields.single.value, 2.0);
        notifier.dispose();
      },
    );

    test('two refreshes completing in reverse order keep the newer', () async {
      var calls = 0;
      final first = Completer<Channel>();
      final second = Completer<Channel>();
      when(mockApi.readChannel(any)).thenAnswer((_) {
        calls++;
        return switch (calls) {
          1 => Future.value(enrichedChannel),
          2 => first.future,
          _ => second.future,
        };
      });
      var feedCalls = 0;
      when(mockApi.readFeed(any, any)).thenAnswer((_) async {
        feedCalls++;
        return FeedData(
          fields: fieldsWithValue(feedCalls.toDouble()),
          statuses: [],
        );
      });
      final reported = <Channel>[];

      final notifier = ChannelDetailNotifier(
        mockApi,
        storage,
        channel,
        onChannelUpdated: reported.add,
      );
      await Future<void>.delayed(Duration.zero);

      final firstRefresh = notifier.refresh();
      final secondRefresh = notifier.refresh();
      second.complete(enrichedChannel.copyWith(name: 'Second'));
      await secondRefresh;
      expect((notifier.state as ChannelDetailLoaded).channel.name, 'Second');

      first.complete(enrichedChannel.copyWith(name: 'First'));
      await firstRefresh;

      final loaded = notifier.state as ChannelDetailLoaded;
      expect(loaded.channel.name, 'Second');
      expect(loaded.fields.single.lastValue, 3.0);
      expect(reported.last.name, 'Second');
      expect(reported.length, 2);
      expect(storage.snapshotFor(channel)!.fields.single.value, 3.0);
      notifier.dispose();
    });

    test(
      'setChannel during sparse-field recovery drops the old recovery',
      () async {
        final edited = channel.copyWith(isPublic: false, apiKey: 'edited-key');
        when(mockApi.readChannel(any)).thenAnswer((inv) async {
          final c = inv.positionalArguments.first as Channel;
          return enrichedChannel.copyWith(
            name: c.apiKey == null ? 'Old' : 'Edited',
          );
        });
        when(mockApi.readFeed(any, any)).thenAnswer((inv) async {
          final c = inv.positionalArguments.first as Channel;
          return FeedData(
            fields: c.apiKey == null
                ? [...fieldsWithValue(1.0), const Field(id: 2, label: 'Hum')]
                : fields,
            statuses: [],
          );
        });
        final recovery = Completer<FieldValue?>();
        when(
          mockApi.readLastFieldEntry(any, any),
        ).thenAnswer((_) => recovery.future);
        final reported = <Channel>[];

        final notifier = ChannelDetailNotifier(
          mockApi,
          storage,
          channel,
          onChannelUpdated: reported.add,
        );
        // Let the old request reach its readLastFieldEntry await.
        await Future<void>.delayed(Duration.zero);
        verify(mockApi.readLastFieldEntry(any, 2)).called(1);

        await notifier.setChannel(edited);
        recovery.complete(FieldValue(createdAt: DateTime(2023), value: 99.0));
        await Future<void>.delayed(Duration.zero);

        final loaded = notifier.state as ChannelDetailLoaded;
        expect(loaded.channel.name, 'Edited');
        expect(loaded.fields.map((f) => f.lastValue).toList(), [23.5, 60.0]);
        expect(reported.map((c) => c.name).toList(), ['Old', 'Edited']);
        final saved = storage.snapshotFor(channel)!;
        expect(saved.fields.map((f) => f.value).toList(), [23.5, 60.0]);
        notifier.dispose();
      },
    );

    test(
      'dispose during an in-flight fetch suppresses callbacks and writes',
      () async {
        final pending = Completer<Channel>();
        when(mockApi.readChannel(any)).thenAnswer((_) => pending.future);
        when(
          mockApi.readFeed(any, any),
        ).thenAnswer((_) async => FeedData(fields: fields, statuses: []));
        final reported = <Channel>[];

        final notifier = ChannelDetailNotifier(
          mockApi,
          storage,
          channel,
          onChannelUpdated: reported.add,
        );
        notifier.dispose();
        pending.complete(enrichedChannel);
        await Future<void>.delayed(Duration.zero);

        expect(reported, isEmpty);
        expect(storage.snapshotFor(channel), isNull);
        expect(notifier.state, isA<ChannelDetailLoading>());
      },
    );

    test('a stale failure does not flip authError or the state', () async {
      var calls = 0;
      final stale = Completer<Channel>();
      when(mockApi.readChannel(any)).thenAnswer((_) {
        calls++;
        return calls == 2 ? stale.future : Future.value(enrichedChannel);
      });
      when(
        mockApi.readFeed(any, any),
      ).thenAnswer((_) async => FeedData(fields: fields, statuses: []));
      final reported = <Channel>[];

      final notifier = ChannelDetailNotifier(
        mockApi,
        storage,
        channel,
        onChannelUpdated: reported.add,
      );
      await Future<void>.delayed(Duration.zero);

      final staleRefresh = notifier.refresh();
      await notifier.refresh();
      expect(reported.length, 2);

      stale.completeError(const ApiException(ApiErrorCode.credentials));
      await staleRefresh;

      final loaded = notifier.state as ChannelDetailLoaded;
      expect(loaded.channel.authError, isFalse);
      expect(loaded.refreshError, isNull);
      expect(reported.length, 2);
      expect(reported.every((c) => !c.authError), isTrue);
      notifier.dispose();
    });
  });
}
