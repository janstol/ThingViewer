import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mockito/mockito.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thingviewer/api/thingspeak_api.dart';
import 'package:thingviewer/backup/backup_service.dart';
import 'package:thingviewer/l10n/app_localizations.dart';
import 'package:thingviewer/models/channel.dart';
import 'package:thingviewer/models/field.dart';
import 'package:thingviewer/screens/channel_detail/channel_detail_screen.dart';
import 'package:thingviewer/screens/channel_list/channel_list_screen.dart';
import 'package:thingviewer/screens/field_chart/field_chart_screen.dart';
import 'package:thingviewer/screens/field_chart/filter_sheet.dart';
import 'package:thingviewer/screens/field_chart/range_selector.dart';
import 'package:thingviewer/screens/field_settings/field_settings_screen.dart';
import 'package:thingviewer/screens/settings/settings_notifier.dart';
import 'package:thingviewer/storage/channel_snapshot_storage.dart';
import 'package:thingviewer/storage/channel_storage.dart';
import 'package:thingviewer/storage/field_settings_storage.dart';
import 'package:thingviewer/storage/pinned_fields_storage.dart';
import 'package:thingviewer/storage/settings_storage.dart';
import 'package:thingviewer/theme.dart';
import 'package:thingviewer/widgets/motion.dart';

import 'channel_detail_notifier_test.mocks.dart';

const _server = 'https://api.thingspeak.com';

final _channels = [
  for (var i = 1; i <= 20; i++)
    Channel(id: i, serverUrl: _server, isPublic: true, name: 'Channel $i'),
];

// Recent, because the default range ends now.
final _end = DateTime.now();
final _values = [
  for (var i = 149; i >= 0; i--)
    FieldValue(
      createdAt: _end.subtract(Duration(hours: i)),
      value: (i % 24).toDouble(),
    ),
];
final _fields = [
  for (var i = 1; i <= 8; i++)
    Field(id: i, label: 'Field $i', values: [_values.last]),
];

/// Widths on both sides of the 600 px breakpoint, ending where it started.
const _fromWide = [600.0, 599.0, 420.0, 601.0, 599.0, 600.0];
const _fromNarrow = [599.0, 600.0, 601.0, 1000.0, 600.0, 599.0];

class _RouteCounter extends NavigatorObserver {
  int depth = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => depth++;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => depth--;
}

/// Key shortcuts depend on the platform, not on the theme.
void _testOnIos(String description, WidgetTesterCallback callback) =>
    testWidgets(
      description,
      callback,
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );

void main() {
  late MockThingSpeakApi api;
  late SharedPreferences prefs;
  late SettingsNotifier settings;
  late _RouteCounter routes;

  setUp(() {
    api = MockThingSpeakApi();
    routes = _RouteCounter();
    when(api.readChannel(any)).thenAnswer((invocation) async {
      final channel = invocation.positionalArguments.first as Channel;
      return channel.copyWith(name: 'Channel ${channel.id}');
    });
    when(
      api.readFeed(any, any),
    ).thenAnswer((_) async => FeedData(fields: _fields, statuses: []));
    when(
      api.readFieldRange(
        any,
        any,
        apiKey: anyNamed('apiKey'),
        start: anyNamed('start'),
        end: anyNamed('end'),
      ),
    ).thenAnswer(
      (_) async => FieldRange(
        field: Field(id: 1, label: 'Field 1', values: _values),
        truncated: false,
      ),
    );
  });

  Future<void> resize(
    WidgetTester tester,
    double width, {
    double height = 500,
  }) async {
    tester.view.physicalSize = Size(width, height);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'at $width x $height');
  }

  Future<void> pumpApp(
    WidgetTester tester,
    Widget Function() home, {
    required double width,
    double height = 500,
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, height);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light.copyWith(platform: TargetPlatform.iOS),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        navigatorObservers: [routes],
        home: home(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpList(
    WidgetTester tester, {
    required double width,
    double height = 500,
    double textScale = 1,
    Channel? start,
    List<Channel>? channels,
  }) async {
    SharedPreferences.setMockInitialValues({
      'channels': Channel.listToJson(channels ?? _channels),
      if (start != null) ...{
        'startChannelId': start.id,
        'startChannelServerUrl': start.serverUrl,
      },
    });
    prefs = await SharedPreferences.getInstance();
    settings = SettingsNotifier(SettingsStorage(prefs));
    final channelStorage = ChannelStorage(prefs);
    final fieldSettings = FieldSettingsStorage(prefs);
    final pins = PinnedFieldsStorage(prefs);
    await pumpApp(
      tester,
      () => ChannelListScreen(
        api: api,
        channelStorage: channelStorage,
        settings: settings,
        fieldSettingsStorage: fieldSettings,
        pinnedFieldsStorage: pins,
        channelSnapshotStorage: ChannelSnapshotStorage(prefs),
        backupService: BackupService(
          channelStorage,
          SettingsStorage(prefs),
          fieldSettings,
          pins,
        ),
      ),
      width: width,
      height: height,
      textScale: textScale,
    );
  }

  Future<void> pumpChart(
    WidgetTester tester, {
    required double width,
    double height = 700,
    double textScale = 1,
  }) async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    settings = SettingsNotifier(SettingsStorage(prefs));
    await pumpApp(
      tester,
      () => FieldChartScreen(
        channel: _channels.first,
        field: Field(id: 1, label: 'Field 1', values: _values),
        api: api,
        settings: settings,
        fieldSettingsStorage: FieldSettingsStorage(prefs),
        pinnedFieldsStorage: PinnedFieldsStorage(prefs),
      ),
      width: width,
      height: height,
      textScale: textScale,
    );
  }

  Finder row(int id) => find.ancestor(
    of: find.text('$_server · $id'),
    matching: find.byType(ListTile),
  );

  Finder inside(Type type, {bool skipOffstage = true}) => find
      .descendant(
        of: find.byType(type, skipOffstage: skipOffstage),
        matching: find.byType(Scrollable, skipOffstage: skipOffstage),
        skipOffstage: skipOffstage,
      )
      .first;

  double offsetOf(WidgetTester tester, Finder scrollable) =>
      tester.state<ScrollableState>(scrollable).position.pixels;

  Channel detailChannel(WidgetTester tester) => tester
      .widget<ChannelDetailScreen>(find.byType(ChannelDetailScreen))
      .channel;

  group('channel list', () {
    _testOnIos('a wide selection and both offsets survive narrowing', (
      tester,
    ) async {
      await pumpList(tester, width: 1000, start: _channels[0]);
      await tester.drag(inside(ReorderableListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tap(row(7));
      await tester.pumpAndSettle();
      await tester.drag(inside(ChannelDetailScreen), const Offset(0, -120));
      await tester.pumpAndSettle();
      final list = offsetOf(tester, inside(ReorderableListView));
      final detail = offsetOf(tester, inside(ChannelDetailScreen));
      expect(list, greaterThan(100));
      expect(detail, greaterThan(50));
      clearInteractions(api);

      for (final width in _fromWide) {
        await resize(tester, width);
        expect(offsetOf(tester, inside(ReorderableListView)), list);
        expect(routes.depth, 1);
        if (width >= 600) {
          expect(detailChannel(tester).id, 7);
          expect(offsetOf(tester, inside(ChannelDetailScreen)), detail);
          expect(tester.widget<ListTile>(row(7)).selected, isTrue);
        } else {
          expect(find.byType(ChannelDetailScreen), findsNothing);
          expect(tester.getSize(find.byType(ReorderableListView)).width, width);
        }
      }
      verifyNever(api.readFeed(any, any));
    });

    _testOnIos('a channel opened while narrow is selected once wide', (
      tester,
    ) async {
      await pumpList(tester, width: 599);
      await tester.drag(inside(ReorderableListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      final list = offsetOf(tester, inside(ReorderableListView));
      await tester.tap(row(7));
      await tester.pumpAndSettle();
      for (final width in _fromNarrow.followedBy([600])) {
        await resize(tester, width);
        expect(routes.depth, 2);
        expect(detailChannel(tester).id, 7);
      }
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      // Both details are on screen here. A shared tag would fly labels into the pane.
      expect(find.byType(ChannelDetailScreen), findsNWidgets(2));
      final tags = tester
          .widgetList<FieldLabelHero>(find.byType(FieldLabelHero))
          .map((hero) => hero.tag)
          .toList();
      expect(tags, isNotEmpty);
      expect(tags.toSet(), hasLength(tags.length));
      await tester.pumpAndSettle();
      expect(routes.depth, 1);
      expect(detailChannel(tester).id, 7);
      expect(offsetOf(tester, inside(ReorderableListView)), list);
    });

    _testOnIos('the start channel opens once', (tester) async {
      await pumpList(tester, width: 599, start: _channels[1]);
      expect(routes.depth, 2);
      await resize(tester, 601);
      expect(routes.depth, 2);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(detailChannel(tester).id, 2);
      await resize(tester, 599);
      expect(routes.depth, 1);
      expect(find.byType(ChannelDetailScreen), findsNothing);
    });

    _testOnIos('a wide start channel is not pushed when narrowing', (
      tester,
    ) async {
      await pumpList(tester, width: 600, start: _channels[1]);
      for (final width in _fromWide) {
        await resize(tester, width);
        expect(routes.depth, 1);
      }
      expect(detailChannel(tester).id, 2);
    });

    _testOnIos('nothing selected stays that way', (tester) async {
      await pumpList(tester, width: 600);
      for (final width in _fromWide) {
        await resize(tester, width);
        expect(routes.depth, 1);
      }
      expect(find.byType(ChannelDetailScreen), findsNothing);
      verifyNever(api.readFeed(any, any));
    });

    _testOnIos('a selection deleted while narrow does not come back', (
      tester,
    ) async {
      await pumpList(tester, width: 1000, start: _channels[1]);
      await resize(tester, 500);
      await tester.drag(row(2), const Offset(-450, 0));
      await tester.pumpAndSettle();
      // The confirmation stays up and acts once across a resize.
      await resize(tester, 700);
      await resize(tester, 500);
      await tester.tap(find.text('DELETE'));
      await tester.pumpAndSettle();
      expect(routes.depth, 1);
      expect(row(2), findsNothing);
      await resize(tester, 1000);
      expect(find.byType(ChannelDetailScreen), findsNothing);
      expect(ChannelStorage(prefs).load().value, hasLength(19));
    });

    for (final startWidth in [1000.0, 500.0]) {
      _testOnIos('channel settings changed in the detail opened at '
          '$startWidth survive resizing', (tester) async {
        await pumpList(tester, width: startWidth);
        await tester.tap(row(1));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Channel settings'));
        await tester.pumpAndSettle();
        await resize(tester, 1500 - startWidth);
        await tester.tap(find.text('Remember selected range'));
        await tester.pumpAndSettle();
        await tester.pageBack();
        await tester.pumpAndSettle();
        if (routes.depth == 2) {
          await tester.pageBack();
          await tester.pumpAndSettle();
        }
        await resize(tester, 500);
        await resize(tester, 1000);
        expect(routes.depth, 1);
        // Refreshing writes the detail's own copy back to storage.
        await tester.tap(find.byTooltip('Refresh'));
        await tester.pumpAndSettle();
        final saved = ChannelStorage(prefs).load().value.first;
        expect(saved.settings.rememberRange, isTrue);
        expect(detailChannel(tester).settings.rememberRange, isTrue);
      });
    }

    _testOnIos('an edit started in the split view is saved once while '
        'narrow', (tester) async {
      await pumpList(tester, width: 1000, start: _channels[1]);
      await tester.tap(find.byTooltip('Channel settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit channel'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).at(1), '77');
      for (final width in _fromWide.followedBy([500])) {
        await resize(tester, width);
        expect(find.text('77'), findsOneWidget);
      }
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final ids = ChannelStorage(prefs).load().value.map((c) => c.id);
      expect(ids.where((id) => id == 77), hasLength(1));
      expect(ids, isNot(contains(2)));
      await resize(tester, 1000);
      while (routes.depth > 1) {
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      expect(detailChannel(tester).id, 77);
    });

    _testOnIos('the hidden detail takes no focus, semantics or Hero', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpList(
        tester,
        width: 1000,
        start: _channels[0],
        channels: _channels.take(2).toList(),
      );
      await resize(tester, 500);
      expect(find.bySemanticsLabel(RegExp('Field 1')), findsNothing);
      for (var i = 0; i < 12; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final focused = FocusManager.instance.primaryFocus?.context;
        expect(
          focused?.findAncestorWidgetOfExactType<ChannelDetailScreen>(),
          isNull,
        );
      }
      // The same channel, so every field tag exists in the hidden pane too.
      await tester.tap(row(1));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(ChannelDetailScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(routes.depth, 1);
      semantics.dispose();
    });

    _testOnIos('there is one add button on the first frame after a resize', (
      tester,
    ) async {
      await pumpList(tester, width: 599);
      for (final width in _fromNarrow) {
        tester.view.physicalSize = Size(width, 500);
        await tester.pump();
        expect(
          find.byType(FloatingActionButton),
          findsOneWidget,
          reason: 'at $width',
        );
        final button = tester.getRect(find.byType(FloatingActionButton));
        expect(button.size, const Size(56, 56));
        expect(button.right, (width >= 600 ? 320 : width) - 16);
        await tester.pumpAndSettle();
      }
    });

    _testOnIos('Page Down scrolls the list from the app bar', (tester) async {
      await pumpList(tester, width: 1000, start: _channels[0]);
      var last = 0.0;
      for (final width in [1000.0, 500.0]) {
        await resize(tester, width);
        Focus.of(
          tester.element(find.byIcon(Icons.settings_outlined)),
        ).requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'at $width');
        final offset = offsetOf(tester, inside(ReorderableListView));
        expect(offset, greaterThan(last));
        last = offset;
      }
    });

    _testOnIos('a short wide window fits large text', (tester) async {
      await pumpList(
        tester,
        width: 1000,
        height: 375,
        textScale: 2.76,
        start: _channels[0],
      );
      expect(tester.takeException(), isNull);
      for (final width in _fromWide) {
        await resize(tester, width, height: 375);
      }
      expect(detailChannel(tester).id, 1);
    });

    _testOnIos('pointer and keyboard select, scroll and go back', (
      tester,
    ) async {
      await pumpList(tester, width: 1000);
      await tester.tap(row(3), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(detailChannel(tester).id, 3);

      final wheel = TestPointer(1, PointerDeviceKind.mouse);
      wheel.hover(tester.getCenter(row(3)));
      await tester.sendEventToBinding(wheel.scroll(const Offset(0, 200)));
      await tester.pumpAndSettle();
      expect(offsetOf(tester, inside(ReorderableListView)), 200);
      expect(offsetOf(tester, inside(ChannelDetailScreen)), 0);

      await resize(tester, 500);
      Focus.of(tester.element(find.text('Channel 5'))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(detailChannel(tester).id, 5);
      await resize(tester, 1000);
      expect(routes.depth, 2);
    });
  });

  _testOnIos('a new channel draft keeps its text, selection and focus', (
    tester,
  ) async {
    await pumpList(tester, width: 1000);
    await tester.tap(find.byTooltip('Add channel'));
    await tester.pumpAndSettle();
    final id = find.byType(TextFormField).at(1);
    await tester.enterText(id, '12345');
    await tester.tap(find.text('Private'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(2), 'SYNTHETIC');
    await tester.showKeyboard(id);
    final editable = find.descendant(
      of: id,
      matching: find.byType(EditableText),
    );
    tester.widget<EditableText>(editable).controller.selection =
        const TextSelection(baseOffset: 1, extentOffset: 3);
    await tester.pump();

    for (final width in _fromWide) {
      await resize(tester, width);
      final field = tester.widget<EditableText>(editable);
      expect(field.controller.text, '12345');
      expect(
        field.controller.selection,
        const TextSelection(baseOffset: 1, extentOffset: 3),
      );
      expect(field.focusNode.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
    }
    expect(
      tester
          .widget<TextFormField>(find.byType(TextFormField).at(2))
          .controller!
          .text,
      'SYNTHETIC',
    );
    expect(routes.depth, 2);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(ChannelStorage(prefs).load().value, hasLength(20));
  });

  _testOnIos('a field settings dialog keeps its draft and applies once', (
    tester,
  ) async {
    await pumpChart(tester, width: 1000);
    await tester.tap(find.byTooltip('Chart settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Title'), 100);
    await tester.tap(find.text('Title'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Draft');
    for (final width in _fromWide) {
      await resize(tester, width);
      expect(find.text('Draft'), findsOneWidget);
      final dialog = tester.getRect(find.text('Apply'));
      expect(dialog.left, greaterThanOrEqualTo(0));
      expect(dialog.right, lessThanOrEqualTo(width));
    }
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.byType(FieldSettingsScreen), findsOneWidget);
    expect(routes.depth, 2);
    expect(find.text('Draft'), findsOneWidget);
    expect(
      FieldSettingsStorage(prefs).settingsFor(_channels.first, 1).title,
      'Draft',
    );

    // Escape dismisses without applying.
    await tester.tap(find.text('Title'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Dropped');
    await resize(tester, 1000);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(routes.depth, 2);
    expect(
      FieldSettingsStorage(prefs).settingsFor(_channels.first, 1).title,
      'Draft',
    );
  });

  _testOnIos('the custom range sheet and date picker keep the picked day', (
    tester,
  ) async {
    await pumpChart(tester, width: 1000);
    await tester.tap(find.byTooltip('Custom range'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('From'));
    await tester.pumpAndSettle();
    expect(routes.depth, 3);
    final picker = find.byType(DatePickerDialog);
    final day = find.descendant(of: picker, matching: find.text('1')).first;
    await tester.tap(day);
    await tester.pumpAndSettle();
    DateTime? selected() => tester
        .widget<CalendarDatePicker>(find.byType(CalendarDatePicker))
        .initialDate;
    final before = selected();
    for (final width in _fromWide) {
      await resize(tester, width, height: 700);
      expect(routes.depth, 3);
      expect(selected(), before);
      final ok = tester.getRect(find.text('OK'));
      expect(ok.right, lessThanOrEqualTo(width));
      expect(ok.bottom, lessThanOrEqualTo(700));
    }
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await resize(tester, 500, height: 700);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.byType(FilterSheet), findsOneWidget);
    await resize(tester, 1000, height: 700);
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(routes.depth, 1);
    final range = tester
        .widget<RangeSelector>(find.byType(RangeSelector))
        .range;
    expect(range.start.day, 1);
  });

  _testOnIos('a zoomed chart keeps its window', (tester) async {
    await pumpChart(tester, width: 1000);
    (double, double) bounds() {
      final data = tester.widget<LineChart>(find.byType(LineChart)).data;
      return (data.minX, data.maxX);
    }

    final full = bounds();
    final center = tester.getCenter(find.byType(LineChart));
    final a = await tester.startGesture(center - const Offset(40, 0));
    final b = await tester.startGesture(
      center + const Offset(40, 0),
      pointer: 20,
    );
    await a.moveBy(const Offset(-80, 0));
    await b.moveBy(const Offset(80, 0));
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    final zoomed = bounds();
    expect(zoomed.$2 - zoomed.$1, lessThan((full.$2 - full.$1) * 0.6));
    clearInteractions(api);

    for (final width in _fromWide) {
      await resize(tester, width, height: 700);
      expect(bounds(), zoomed);
      await resize(tester, width, height: 375);
      expect(bounds(), zoomed);
    }
    verifyNever(
      api.readFieldRange(
        any,
        any,
        apiKey: anyNamed('apiKey'),
        start: anyNamed('start'),
        end: anyNamed('end'),
      ),
    );
  });

  _testOnIos('a paged table keeps its page and offset', (tester) async {
    await pumpChart(tester, width: 1000);
    await tester.tap(find.byTooltip('Table view'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    final list = find
        .descendant(of: find.byType(Scrollbar), matching: find.byType(ListView))
        .first;
    await tester.drag(list, const Offset(0, -300));
    await tester.pumpAndSettle();
    final scrollable = find.descendant(
      of: list,
      matching: find.byType(Scrollable),
    );
    final offset = offsetOf(tester, scrollable);
    expect(offset, greaterThan(100));
    for (final width in _fromWide) {
      await resize(tester, width, height: 700);
      expect(find.text('Page 2 of 3'), findsOneWidget);
      expect(offsetOf(tester, scrollable), offset);
    }
  });
}
