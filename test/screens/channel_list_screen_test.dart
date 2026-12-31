import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thingviewer/api/thingspeak_api.dart';
import 'package:thingviewer/l10n/app_localizations.dart';
import 'package:thingviewer/models/channel.dart';
import 'package:thingviewer/models/channel_snapshot.dart';
import 'package:thingviewer/models/field.dart';
import 'package:thingviewer/backup/backup_service.dart';
import 'package:thingviewer/screens/channel_detail/channel_detail_screen.dart';
import 'package:thingviewer/screens/channel_list/channel_list_screen.dart';
import 'package:thingviewer/screens/channel_list/pinned_section.dart';
import 'package:thingviewer/screens/field_chart/field_chart_screen.dart';
import 'package:thingviewer/screens/settings/settings_notifier.dart';
import 'package:thingviewer/storage/channel_snapshot_storage.dart';
import 'package:thingviewer/storage/channel_storage.dart';
import 'package:thingviewer/storage/field_settings_storage.dart';
import 'package:thingviewer/storage/pinned_fields_storage.dart';
import 'package:thingviewer/storage/settings_storage.dart';
import 'package:thingviewer/theme.dart';

import 'channel_detail_notifier_test.mocks.dart';

const _channel = Channel(
  id: 1,
  serverUrl: 'https://api.thingspeak.com',
  isPublic: true,
  name: 'My Channel',
);

const _otherChannel = Channel(
  id: 2,
  serverUrl: 'https://api.thingspeak.com',
  isPublic: true,
  name: 'Other Channel',
);

const _authErrorChannel = Channel(
  id: 3,
  serverUrl: 'https://api.thingspeak.com',
  isPublic: false,
  apiKey: 'bad-key',
  name: 'Broken Channel',
  authError: true,
);

final _fields = [
  Field(
    id: 1,
    label: 'Temp',
    values: [FieldValue(createdAt: DateTime(2024), value: 23.5)],
  ),
];

Widget _wrap(Widget child) => MaterialApp(
  theme: AppTheme.light,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: child,
);

Widget _wrapScaled(Widget child, double scale) => MaterialApp(
  theme: AppTheme.light,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: child,
);

// Simulates the opaque 3-button nav bar Android reserves at the bottom of
// the window once the app draws edge-to-edge (Android 15+ / API 35+).
Widget _wrapWithBottomInset(Widget child, double bottom) => MaterialApp(
  theme: AppTheme.light,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      padding: EdgeInsets.only(bottom: bottom),
      viewPadding: EdgeInsets.only(bottom: bottom),
    ),
    child: child!,
  ),
  home: child,
);

Future<SettingsNotifier> _settings() async {
  final prefs = await SharedPreferences.getInstance();
  return SettingsNotifier(SettingsStorage(prefs));
}

Future<FieldSettingsStorage> _fieldSettingsStorage() async {
  final prefs = await SharedPreferences.getInstance();
  return FieldSettingsStorage(prefs);
}

Future<PinnedFieldsStorage> _pinnedFieldsStorage() async {
  final prefs = await SharedPreferences.getInstance();
  return PinnedFieldsStorage(prefs);
}

Future<ChannelSnapshotStorage> _channelSnapshotStorage() async {
  final prefs = await SharedPreferences.getInstance();
  return ChannelSnapshotStorage(prefs);
}

Future<BackupService> _backupService() async {
  final prefs = await SharedPreferences.getInstance();
  return BackupService(
    ChannelStorage(prefs),
    SettingsStorage(prefs),
    FieldSettingsStorage(prefs),
    PinnedFieldsStorage(prefs),
  );
}

void main() {
  late MockThingSpeakApi mockApi;

  setUp(() {
    mockApi = MockThingSpeakApi();
  });

  testWidgets('failed identity edit restarts the pinned refresh', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      'channels': Channel.listToJson([_channel, _otherChannel]),
      'startChannelId': _channel.id,
      'startChannelServerUrl': _channel.serverUrl,
    });
    final pins = await _pinnedFieldsStorage();
    await pins.toggle(_otherChannel, 1);
    when(mockApi.readChannel(any)).thenAnswer((_) async => _channel);
    when(
      mockApi.readFeed(any, any),
    ).thenAnswer((_) async => FeedData(fields: _fields, statuses: []));
    await tester.pumpWidget(
      _wrap(
        ChannelListScreen(
          api: mockApi,
          channelStorage: ChannelStorage(await SharedPreferences.getInstance()),
          settings: await _settings(),
          fieldSettingsStorage: await _fieldSettingsStorage(),
          pinnedFieldsStorage: pins,
          channelSnapshotStorage: await _channelSnapshotStorage(),
          backupService: await _backupService(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final detail = tester.widget<ChannelDetailScreen>(
      find.byType(ChannelDetailScreen),
    );
    clearInteractions(mockApi);
    await expectLater(
      detail.onChannelEdited!(_channel, _otherChannel),
      throwsStateError,
    );
    await tester.pumpAndSettle();
    verify(mockApi.readFeed(_otherChannel, any)).called(1);
  });

  testWidgets('shows empty-state message with no saved channels', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final storage = ChannelStorage(await SharedPreferences.getInstance());

    await tester.pumpWidget(
      _wrap(
        ChannelListScreen(
          api: mockApi,
          channelStorage: storage,
          settings: await _settings(),
          fieldSettingsStorage: await _fieldSettingsStorage(),
          pinnedFieldsStorage: await _pinnedFieldsStorage(),
          channelSnapshotStorage: await _channelSnapshotStorage(),
          backupService: await _backupService(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No saved channels. Tap + to add one.'), findsOneWidget);
  });

  testWidgets('renders a tile for each saved channel', (tester) async {
    SharedPreferences.setMockInitialValues({
      'channels': Channel.listToJson([_channel]),
    });
    final storage = ChannelStorage(await SharedPreferences.getInstance());

    await tester.pumpWidget(
      _wrap(
        ChannelListScreen(
          api: mockApi,
          channelStorage: storage,
          settings: await _settings(),
          fieldSettingsStorage: await _fieldSettingsStorage(),
          pinnedFieldsStorage: await _pinnedFieldsStorage(),
          channelSnapshotStorage: await _channelSnapshotStorage(),
          backupService: await _backupService(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('My Channel'), findsOneWidget);
  });

  group('reordering', () {
    Future<void> pumpTwoChannels(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'channels': Channel.listToJson([_channel, _otherChannel]),
      });
      await tester.pumpWidget(
        MaterialApp(
          // AppTheme.light is created once per test process, so its platform
          // is whatever the first test ran on. Match the current variant.
          theme: AppTheme.light.copyWith(platform: defaultTargetPlatform),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ChannelListScreen(
            api: mockApi,
            channelStorage: ChannelStorage(
              await SharedPreferences.getInstance(),
            ),
            settings: await _settings(),
            fieldSettingsStorage: await _fieldSettingsStorage(),
            pinnedFieldsStorage: await _pinnedFieldsStorage(),
            channelSnapshotStorage: await _channelSnapshotStorage(),
            backupService: await _backupService(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> dragDown(
      WidgetTester tester,
      Finder from, {
      Duration hold = Duration.zero,
    }) async {
      final gesture = await tester.startGesture(tester.getCenter(from));
      await tester.pump(hold);
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(0, 30));
        await tester.pump(const Duration(milliseconds: 20));
      }
      await gesture.up();
      await tester.pumpAndSettle();
    }

    Future<List<int>> savedOrder() async => ChannelStorage(
      await SharedPreferences.getInstance(),
    ).loadChannels().map((c) => c.id).toList();

    testWidgets(
      'desktop shows one drag handle per channel, and dragging it reorders',
      (tester) async {
        await pumpTwoChannels(tester);

        expect(find.byIcon(Icons.drag_handle), findsNWidgets(2));

        await dragDown(tester, find.byIcon(Icons.drag_handle).first);

        expect(await savedOrder(), [2, 1]);
      },
      variant: TargetPlatformVariant.desktop(),
    );

    testWidgets('touch platforms reorder with a long press on the row', (
      tester,
    ) async {
      await pumpTwoChannels(tester);

      expect(find.byIcon(Icons.drag_handle), findsNWidgets(2));

      await dragDown(
        tester,
        find.text('My Channel'),
        hold: kLongPressTimeout + const Duration(milliseconds: 100),
      );

      expect(await savedOrder(), [2, 1]);
    }, variant: TargetPlatformVariant.mobile());
  });

  testWidgets('cancelling the swipe-to-dismiss dialog keeps the channel', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'channels': Channel.listToJson([_channel]),
    });
    final storage = ChannelStorage(await SharedPreferences.getInstance());

    await tester.pumpWidget(
      _wrap(
        ChannelListScreen(
          api: mockApi,
          channelStorage: storage,
          settings: await _settings(),
          fieldSettingsStorage: await _fieldSettingsStorage(),
          pinnedFieldsStorage: await _pinnedFieldsStorage(),
          channelSnapshotStorage: await _channelSnapshotStorage(),
          backupService: await _backupService(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.drag(find.text('My Channel'), const Offset(-500, 0));
    await tester.pumpAndSettle();

    expect(find.text('Remove channel?'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.text('My Channel'), findsOneWidget);
  });

  testWidgets(
    'confirming swipe-to-dismiss removes the channel and throws nothing, '
    'even with a cached snapshot also being removed',
    (tester) async {
      // A cached snapshot for the deleted channel means
      // ChannelSnapshotStorage.remove also has something to write and
      // notify about, racing the notifier's own removal — the scenario
      // that used to flash Dismissible's "still part of the tree" error.
      SharedPreferences.setMockInitialValues({
        'channels': Channel.listToJson([_channel]),
        'channelSnapshots':
            '{"https://api.thingspeak.com|1":'
            '{"fields":[],"statuses":[],'
            '"fetchedAt":"2024-01-01T00:00:00.000"}}',
      });
      final storage = ChannelStorage(await SharedPreferences.getInstance());

      await tester.pumpWidget(
        _wrap(
          ChannelListScreen(
            api: mockApi,
            channelStorage: storage,
            settings: await _settings(),
            fieldSettingsStorage: await _fieldSettingsStorage(),
            pinnedFieldsStorage: await _pinnedFieldsStorage(),
            channelSnapshotStorage: await _channelSnapshotStorage(),
            backupService: await _backupService(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.drag(find.text('My Channel'), const Offset(-500, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('DELETE'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('My Channel'), findsNothing);
    },
  );

  group('start channel', () {
    setUp(() {
      when(mockApi.readChannel(any)).thenAnswer((_) async => _channel);
      when(
        mockApi.readFeed(any, any),
      ).thenAnswer((_) async => FeedData(fields: _fields, statuses: []));
    });

    testWidgets(
      'set to a saved channel opens its detail screen, Back returns to the list',
      (tester) async {
        // Narrow (phone) layout: the default 800x600 test surface is wide
        // enough to trigger the tablet split view instead.
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        SharedPreferences.setMockInitialValues({
          'channels': Channel.listToJson([_channel, _otherChannel]),
          'startChannelId': _channel.id,
          'startChannelServerUrl': _channel.serverUrl,
        });
        final storage = ChannelStorage(await SharedPreferences.getInstance());

        await tester.pumpWidget(
          _wrap(
            ChannelListScreen(
              api: mockApi,
              channelStorage: storage,
              settings: await _settings(),
              fieldSettingsStorage: await _fieldSettingsStorage(),
              pinnedFieldsStorage: await _pinnedFieldsStorage(),
              channelSnapshotStorage: await _channelSnapshotStorage(),
              backupService: await _backupService(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Temp'), findsOneWidget);

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        expect(find.text('My Channel'), findsOneWidget);
        expect(find.text('Other Channel'), findsOneWidget);
      },
    );

    testWidgets('unset shows the channel list', (tester) async {
      SharedPreferences.setMockInitialValues({
        'channels': Channel.listToJson([_channel, _otherChannel]),
      });
      final storage = ChannelStorage(await SharedPreferences.getInstance());

      await tester.pumpWidget(
        _wrap(
          ChannelListScreen(
            api: mockApi,
            channelStorage: storage,
            settings: await _settings(),
            fieldSettingsStorage: await _fieldSettingsStorage(),
            pinnedFieldsStorage: await _pinnedFieldsStorage(),
            channelSnapshotStorage: await _channelSnapshotStorage(),
            backupService: await _backupService(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('My Channel'), findsOneWidget);
      expect(find.text('Other Channel'), findsOneWidget);
    });

    testWidgets('a stale (deleted) channel identity falls back to the list', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'channels': Channel.listToJson([_otherChannel]),
        'startChannelId': _channel.id,
        'startChannelServerUrl': _channel.serverUrl,
      });
      final storage = ChannelStorage(await SharedPreferences.getInstance());

      await tester.pumpWidget(
        _wrap(
          ChannelListScreen(
            api: mockApi,
            channelStorage: storage,
            settings: await _settings(),
            fieldSettingsStorage: await _fieldSettingsStorage(),
            pinnedFieldsStorage: await _pinnedFieldsStorage(),
            channelSnapshotStorage: await _channelSnapshotStorage(),
            backupService: await _backupService(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Other Channel'), findsOneWidget);
    });
  });

  testWidgets(
    'the last channel clears the FAB and the nav bar inset when scrolled '
    'into view',
    (tester) async {
      // Narrow layout, small enough that 12 channels overflow the viewport.
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const bottomInset = 48.0;
      final channels = List.generate(
        12,
        (i) => Channel(
          id: i + 1,
          serverUrl: 'https://api.thingspeak.com',
          isPublic: true,
          name: 'Channel ${i + 1}',
        ),
      );
      SharedPreferences.setMockInitialValues({
        'channels': Channel.listToJson(channels),
      });
      final storage = ChannelStorage(await SharedPreferences.getInstance());

      await tester.pumpWidget(
        _wrapWithBottomInset(
          ChannelListScreen(
            api: mockApi,
            channelStorage: storage,
            settings: await _settings(),
            fieldSettingsStorage: await _fieldSettingsStorage(),
            pinnedFieldsStorage: await _pinnedFieldsStorage(),
            channelSnapshotStorage: await _channelSnapshotStorage(),
            backupService: await _backupService(),
          ),
          bottomInset,
        ),
      );
      await tester.pumpAndSettle();

      final lastTile = find.widgetWithText(ListTile, 'Channel 12');
      await tester.dragUntilVisible(
        lastTile,
        find.byType(Scrollable),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();

      final tileRect = tester.getRect(lastTile);
      final fabRect = tester.getRect(find.byType(FloatingActionButton));

      expect(
        tileRect.bottom,
        lessThanOrEqualTo(800 - bottomInset),
        reason: 'last tile must not sit under the simulated nav bar',
      );
      expect(
        tileRect.overlaps(fabRect),
        isFalse,
        reason: 'last tile must not sit under the FAB',
      );
    },
  );

  testWidgets('the auth-error subtitle does not overflow at 2x text scale', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'channels': Channel.listToJson([_authErrorChannel]),
    });
    final storage = ChannelStorage(await SharedPreferences.getInstance());

    await tester.pumpWidget(
      _wrapScaled(
        ChannelListScreen(
          api: mockApi,
          channelStorage: storage,
          settings: await _settings(),
          fieldSettingsStorage: await _fieldSettingsStorage(),
          pinnedFieldsStorage: await _pinnedFieldsStorage(),
          channelSnapshotStorage: await _channelSnapshotStorage(),
          backupService: await _backupService(),
        ),
        2,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Broken Channel'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed pin opens the affected channel with its error', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      'channels': Channel.listToJson([_channel, _otherChannel]),
    });
    final pins = await _pinnedFieldsStorage();
    await pins.toggle(_otherChannel, 1);
    when(
      mockApi.readFeed(any, any),
    ).thenThrow(const ApiException(ApiErrorCode.tls));
    when(
      mockApi.readChannel(_otherChannel),
    ).thenAnswer((_) async => _otherChannel);
    await tester.pumpWidget(
      _wrap(
        ChannelListScreen(
          api: mockApi,
          channelStorage: ChannelStorage(await SharedPreferences.getInstance()),
          settings: await _settings(),
          fieldSettingsStorage: await _fieldSettingsStorage(),
          pinnedFieldsStorage: pins,
          channelSnapshotStorage: await _channelSnapshotStorage(),
          backupService: await _backupService(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unavailable'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ChannelDetailScreen>(find.byType(ChannelDetailScreen))
          .channel,
      _otherChannel,
    );
    expect(find.textContaining('Secure connection failed'), findsOneWidget);
    expect(find.byType(FieldChartScreen), findsNothing);
  });

  testWidgets(
    'tapping a pinned field whose last reading is older than the default '
    'chart range explains why it is empty and gets to the values in one tap',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'channels': Channel.listToJson([_channel]),
      });
      final storage = ChannelStorage(await SharedPreferences.getInstance());
      final pinnedFieldsStorage = await _pinnedFieldsStorage();
      await pinnedFieldsStorage.toggle(_channel, 1);
      final channelSnapshotStorage = await _channelSnapshotStorage();
      final staleValueAt = DateTime.now().subtract(const Duration(days: 30));
      await channelSnapshotStorage.save(
        _channel,
        ChannelSnapshot(
          fields: [
            FieldSnapshot(
              id: 1,
              label: 'Temp',
              value: 23.5,
              valueAt: staleValueAt,
            ),
          ],
          fetchedAt: DateTime.now(),
        ),
      );

      when(mockApi.readFeed(any, any)).thenAnswer(
        (_) async => FeedData(
          fields: [
            Field(
              id: 1,
              label: 'Temp',
              values: [FieldValue(createdAt: staleValueAt, value: 23.5)],
            ),
          ],
          statuses: [],
        ),
      );
      when(
        mockApi.readFieldRange(
          any,
          any,
          apiKey: anyNamed('apiKey'),
          start: anyNamed('start'),
          end: anyNamed('end'),
        ),
      ).thenAnswer(
        (_) async => FieldRange(
          field: Field(
            id: 1,
            label: 'Temp',
            values: [FieldValue(createdAt: staleValueAt, value: 23.5)],
          ),
          truncated: false,
        ),
      );

      await tester.pumpWidget(
        _wrap(
          ChannelListScreen(
            api: mockApi,
            channelStorage: storage,
            settings: await _settings(),
            fieldSettingsStorage: await _fieldSettingsStorage(),
            pinnedFieldsStorage: pinnedFieldsStorage,
            channelSnapshotStorage: channelSnapshotStorage,
            backupService: await _backupService(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Temp'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Last reading'), findsOneWidget);

      await tester.tap(find.text('Show last reading'));
      await tester.pumpAndSettle();

      expect(find.text('No values for the selected date range.'), findsNothing);
      expect(find.byType(LineChart), findsOneWidget);
    },
  );

  group('channel row data line', () {
    testWidgets('a channel with a seeded snapshot shows the freshness age; one '
        'without a snapshot shows only the identity line', (tester) async {
      SharedPreferences.setMockInitialValues({
        'channels': Channel.listToJson([_channel, _otherChannel]),
      });
      final storage = ChannelStorage(await SharedPreferences.getInstance());
      final channelSnapshotStorage = await _channelSnapshotStorage();
      // A margin past the nominal 2 days: `now` on the row is the
      // screen's own captured clock, always a hair earlier than this
      // calculation, and `formatEntryAge` floors — an exact 2-day gap
      // would read back as "1 day ago".
      final valueAt = DateTime.now().subtract(
        const Duration(days: 2, hours: 12),
      );
      await channelSnapshotStorage.save(
        _channel,
        ChannelSnapshot(
          fields: [
            FieldSnapshot(id: 1, label: 'Temp', value: 23.5, valueAt: valueAt),
          ],
          fetchedAt: DateTime.now(),
        ),
      );

      await tester.pumpWidget(
        _wrap(
          ChannelListScreen(
            api: mockApi,
            channelStorage: storage,
            settings: await _settings(),
            fieldSettingsStorage: await _fieldSettingsStorage(),
            pinnedFieldsStorage: await _pinnedFieldsStorage(),
            channelSnapshotStorage: channelSnapshotStorage,
            backupService: await _backupService(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // _channel has a snapshot: just the freshness age, no field values.
      expect(find.text('2 days ago'), findsOneWidget);
      // Both tiles keep their identity line regardless of snapshot state.
      expect(find.text('https://api.thingspeak.com · 1'), findsOneWidget);
      expect(find.text('https://api.thingspeak.com · 2'), findsOneWidget);
    });

    testWidgets(
      'saving a snapshot while the list is mounted rebuilds the row',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'channels': Channel.listToJson([_channel]),
        });
        final storage = ChannelStorage(await SharedPreferences.getInstance());
        final channelSnapshotStorage = await _channelSnapshotStorage();

        await tester.pumpWidget(
          _wrap(
            ChannelListScreen(
              api: mockApi,
              channelStorage: storage,
              settings: await _settings(),
              fieldSettingsStorage: await _fieldSettingsStorage(),
              pinnedFieldsStorage: await _pinnedFieldsStorage(),
              channelSnapshotStorage: channelSnapshotStorage,
              backupService: await _backupService(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('ago'), findsNothing);

        // A margin past the nominal 2 days: `now` on the row is the
        // screen's own captured clock, always a hair earlier than this
        // calculation, and `formatEntryAge` floors — an exact 2-day gap
        // would read back as "1 day ago".
        final valueAt = DateTime.now().subtract(
          const Duration(days: 2, hours: 12),
        );
        await channelSnapshotStorage.save(
          _channel,
          ChannelSnapshot(
            fields: [
              FieldSnapshot(
                id: 1,
                label: 'Temp',
                value: 23.5,
                valueAt: valueAt,
              ),
            ],
            fetchedAt: DateTime.now(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('2 days ago'), findsOneWidget);
      },
    );
  });

  testWidgets(
    'wide layout keeps the add button inside the list panel, clear of the detail panel',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({
        'channels': Channel.listToJson([_channel]),
        'startChannelId': _channel.id,
        'startChannelServerUrl': _channel.serverUrl,
      });
      final storage = ChannelStorage(await SharedPreferences.getInstance());
      when(mockApi.readChannel(any)).thenAnswer((_) async => _channel);
      when(
        mockApi.readFeed(any, any),
      ).thenAnswer((_) async => FeedData(fields: _fields, statuses: []));

      await tester.pumpWidget(
        _wrap(
          ChannelListScreen(
            api: mockApi,
            channelStorage: storage,
            settings: await _settings(),
            fieldSettingsStorage: await _fieldSettingsStorage(),
            pinnedFieldsStorage: await _pinnedFieldsStorage(),
            channelSnapshotStorage: await _channelSnapshotStorage(),
            backupService: await _backupService(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final fabRect = tester.getRect(find.byType(FloatingActionButton));
      final detailRect = tester.getRect(find.byType(ChannelDetailScreen));
      expect(fabRect.right, lessThanOrEqualTo(320));
      expect(fabRect.overlaps(detailRect), isFalse);
    },
  );

  group('wide layout field label Hero', () {
    // A pinned field can render twice at once in the wide/tablet layout:
    // once in the left panel's pinned section, once in the right panel's
    // embedded ChannelDetailScreen field list, both under one Navigator.
    // The pinned tile deliberately never gets a Hero tag (see
    // FieldChartScreen.heroTag) — two Heroes sharing a tag in one subtree
    // is a hard Flutter assertion, and this pins that decision.
    testWidgets(
      'tapping a pinned tile whose field is also shown in the selected '
      'channel opens the chart with no duplicate-tag assertion',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'channels': Channel.listToJson([_channel]),
          'startChannelId': _channel.id,
          'startChannelServerUrl': _channel.serverUrl,
        });
        final storage = ChannelStorage(await SharedPreferences.getInstance());
        final pinnedFieldsStorage = await _pinnedFieldsStorage();
        await pinnedFieldsStorage.toggle(_channel, 1);

        when(mockApi.readChannel(any)).thenAnswer((_) async => _channel);
        when(
          mockApi.readFeed(any, any),
        ).thenAnswer((_) async => FeedData(fields: _fields, statuses: []));
        when(
          mockApi.readFieldRange(
            any,
            any,
            apiKey: anyNamed('apiKey'),
            start: anyNamed('start'),
            end: anyNamed('end'),
          ),
        ).thenAnswer(
          (_) async => FieldRange(field: _fields.first, truncated: false),
        );

        await tester.pumpWidget(
          _wrap(
            ChannelListScreen(
              api: mockApi,
              channelStorage: storage,
              settings: await _settings(),
              fieldSettingsStorage: await _fieldSettingsStorage(),
              pinnedFieldsStorage: pinnedFieldsStorage,
              channelSnapshotStorage: await _channelSnapshotStorage(),
              backupService: await _backupService(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Present twice: once pinned (left panel), once in the selected
        // channel's own field list (right panel).
        expect(find.text('Temp'), findsNWidgets(2));

        await tester.tap(
          find.descendant(
            of: find.byType(PinnedSection),
            matching: find.text('Temp'),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(FieldChartScreen), findsOneWidget);
      },
    );

    testWidgets(
      'a pinned chart opens with channel settings edited in the detail '
      'panel',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'channels': Channel.listToJson([_channel]),
          'startChannelId': _channel.id,
          'startChannelServerUrl': _channel.serverUrl,
        });
        final storage = ChannelStorage(await SharedPreferences.getInstance());
        final pinnedFieldsStorage = await _pinnedFieldsStorage();
        await pinnedFieldsStorage.toggle(_channel, 1);

        when(mockApi.readChannel(any)).thenAnswer((_) async => _channel);
        when(
          mockApi.readFeed(any, any),
        ).thenAnswer((_) async => FeedData(fields: _fields, statuses: []));
        when(
          mockApi.readFieldRange(
            any,
            any,
            apiKey: anyNamed('apiKey'),
            start: anyNamed('start'),
            end: anyNamed('end'),
          ),
        ).thenAnswer(
          (_) async => FieldRange(field: _fields.first, truncated: false),
        );

        await tester.pumpWidget(
          _wrap(
            ChannelListScreen(
              api: mockApi,
              channelStorage: storage,
              settings: await _settings(),
              fieldSettingsStorage: await _fieldSettingsStorage(),
              pinnedFieldsStorage: pinnedFieldsStorage,
              channelSnapshotStorage: await _channelSnapshotStorage(),
              backupService: await _backupService(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Channel settings'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Remember selected range'));
        await tester.pumpAndSettle();
        await tester.pageBack();
        await tester.pumpAndSettle();

        await tester.tap(
          find.descendant(
            of: find.byType(PinnedSection),
            matching: find.text('Temp'),
          ),
        );
        await tester.pumpAndSettle();

        final chart = tester.widget<FieldChartScreen>(
          find.byType(FieldChartScreen),
        );
        expect(chart.channel.settings.rememberRange, isTrue);
      },
    );
  });
}
