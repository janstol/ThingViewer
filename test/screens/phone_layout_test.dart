import 'dart:ui' show CheckedState, Tristate;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mockito/mockito.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thingviewer/api/thingspeak_api.dart';
import 'package:thingviewer/l10n/app_localizations.dart';
import 'package:thingviewer/models/channel.dart';
import 'package:thingviewer/models/channel_snapshot.dart';
import 'package:thingviewer/models/field.dart';
import 'package:thingviewer/models/field_chart_settings.dart';
import 'package:thingviewer/models/pinned_field.dart';
import 'package:thingviewer/screens/channel_add/channel_add_screen.dart';
import 'package:thingviewer/screens/channel_detail/channel_detail_screen.dart';
import 'package:thingviewer/screens/channel_list/pinned_notifier.dart';
import 'package:thingviewer/screens/channel_list/pinned_section.dart';
import 'package:thingviewer/screens/field_chart/field_chart_screen.dart';
import 'package:thingviewer/screens/field_settings/field_settings_screen.dart';
import 'package:thingviewer/screens/settings/settings_notifier.dart';
import 'package:thingviewer/storage/channel_snapshot_storage.dart';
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

final _now = DateTime.now();
final _field = Field(
  id: 1,
  label: 'Temp',
  values: [
    FieldValue(createdAt: _now.subtract(const Duration(days: 2)), value: 1),
    FieldValue(createdAt: _now.subtract(const Duration(days: 1)), value: 2),
    FieldValue(createdAt: _now, value: 3),
  ],
);

// Logical sizes and insets measured on an iPhone SE (3rd generation) and an iPhone 18 Pro Max.
const _sePortrait = Size(375, 667);
const _seLandscape = Size(667, 375);
const _proMaxLandscape = Size(956, 440);
const _proMaxLandscapePadding = FakeViewPadding(
  left: 62,
  right: 62,
  bottom: 21,
);

/// iOS text scale of the "accessibility extra large" size.
const _accessibilityScale = 2.76;

void _setView(
  WidgetTester tester,
  Size size, {
  FakeViewPadding padding = FakeViewPadding.zero,
  double keyboard = 0,
  double textScale = 1,
}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.padding = padding;
  tester.view.viewPadding = padding;
  tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// Doubles body text but leaves sizes from 100 up unscaled, like Android 14 at its largest font size.
class _NonLinearScaler extends TextScaler {
  const _NonLinearScaler();

  @override
  double scale(double fontSize) => switch (fontSize) {
    <= 20 => fontSize * 2,
    >= 100 => fontSize,
    _ => 40 + (fontSize - 20) * 0.75,
  };

  @override
  double get textScaleFactor => 2;
}

Widget _wrap(Widget child) => MaterialApp(
  theme: AppTheme.light.copyWith(platform: TargetPlatform.iOS),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: child,
);

void main() {
  late MockThingSpeakApi api;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    api = MockThingSpeakApi();
    when(
      api.readFieldRange(
        any,
        any,
        apiKey: anyNamed('apiKey'),
        start: anyNamed('start'),
        end: anyNamed('end'),
      ),
    ).thenAnswer((_) async => FieldRange(field: _field, truncated: false));
    when(api.readChannel(any)).thenAnswer((_) async => _channel);
    when(
      api.readFeed(any, any),
    ).thenAnswer((_) async => FeedData(fields: [_field], statuses: []));
  });

  Widget chart() => FieldChartScreen(
    channel: _channel,
    field: _field,
    api: api,
    settings: SettingsNotifier(SettingsStorage(prefs)),
    fieldSettingsStorage: FieldSettingsStorage(prefs),
    pinnedFieldsStorage: PinnedFieldsStorage(prefs),
  );

  Widget detail() => ChannelDetailScreen(
    channel: _channel,
    api: api,
    settings: SettingsNotifier(SettingsStorage(prefs)),
    fieldSettingsStorage: FieldSettingsStorage(prefs),
    pinnedFieldsStorage: PinnedFieldsStorage(prefs),
    channelSnapshotStorage: ChannelSnapshotStorage(prefs),
  );

  group('channel form', () {
    testWidgets('tapping outside the fields closes the number pad', (
      tester,
    ) async {
      _setView(tester, _sePortrait, keyboard: 218);
      await tester.pumpWidget(_wrap(ChannelAddScreen(api: api)));
      await tester.tap(find.byType(TextFormField).at(1));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);

      await tester.tapAt(const Offset(200, 430));
      await tester.pumpAndSettle();

      expect(tester.testTextInput.isVisible, isFalse);
    });

    testWidgets('dragging closes the number pad and Save stays reachable in '
        'landscape', (tester) async {
      _setView(tester, _seLandscape, keyboard: 168);
      await tester.pumpWidget(_wrap(ChannelAddScreen(api: api)));
      await tester.tap(find.byType(TextFormField).at(1));
      await tester.pumpAndSettle();

      await tester.dragFrom(const Offset(300, 190), const Offset(0, -250));
      await tester.pumpAndSettle();

      expect(tester.testTextInput.isVisible, isFalse);
      expect(
        tester.getRect(find.widgetWithText(FilledButton, 'Save')).bottom,
        lessThanOrEqualTo(375 - 168),
      );
    });

    testWidgets('validation messages are not cut off at large text', (
      tester,
    ) async {
      _setView(tester, _sePortrait, textScale: _accessibilityScale);
      await tester.pumpWidget(_wrap(ChannelAddScreen(api: api)));
      await tester.tap(find.text('Private'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Save'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final message = tester.renderObject<RenderParagraph>(
        find.text('API key is required for private channels'),
      );
      expect(message.didExceedMaxLines, isFalse);
    });
  });

  for (final tile in ['Title', 'Y-axis min']) {
    for (final scale in [1.0, _accessibilityScale]) {
      testWidgets('$tile dialog fits above the landscape keyboard at '
          '${scale}x text', (tester) async {
        _setView(tester, _seLandscape, textScale: scale);
        await tester.pumpWidget(
          _wrap(
            FieldSettingsScreen(
              channel: _channel,
              field: _field,
              settings: FieldChartSettings.defaults,
              onChanged: (_) {},
            ),
          ),
        );
        await tester.scrollUntilVisible(
          find.text(tile),
          100,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text(tile));
        await tester.pumpAndSettle();
        await tester.tap(find.text(tile));
        tester.view.viewInsets = const FakeViewPadding(bottom: 205);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          tester.getRect(find.widgetWithText(FilledButton, 'Apply')).bottom,
          lessThanOrEqualTo(375 - 205),
        );
        expect(find.byType(TextField).hitTestable(), findsOneWidget);
      });
    }
  }

  group('edge swipe on the chart', () {
    Future<void> openChart(WidgetTester tester) async {
      _setView(tester, _sePortrait);
      await tester.pumpWidget(_wrap(detail()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Temp'));
      await tester.pumpAndSettle();
      expect(find.byType(LineChart), findsOneWidget);
    }

    testWidgets('a short swipe cancels and the chart still responds', (
      tester,
    ) async {
      await openChart(tester);
      final gesture = await tester.startGesture(const Offset(2, 400));
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump(const Duration(milliseconds: 500));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.byType(FieldChartScreen), findsOneWidget);
      await tester.tap(find.byTooltip('Table view'));
      await tester.pumpAndSettle();
      expect(find.text('Value'), findsOneWidget);
    });

    testWidgets('a full swipe pops only the chart', (tester) async {
      await openChart(tester);
      await tester.timedDragFrom(
        const Offset(2, 400),
        const Offset(330, 0),
        const Duration(milliseconds: 200),
      );
      await tester.pumpAndSettle();

      expect(find.byType(FieldChartScreen), findsNothing);
      expect(find.byType(ChannelDetailScreen), findsOneWidget);
    });
  });

  testWidgets('VoiceOver gets each range name once, with its selected state', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    _setView(tester, _sePortrait);
    await tester.pumpWidget(_wrap(chart()));
    await tester.pumpAndSettle();

    for (final (short, name, selected) in [
      ('1h', 'Last hour', false),
      ('7d', 'Last 7 days', true),
    ]) {
      final data = tester.getSemantics(find.text(short)).getSemanticsData();
      expect('${data.label}${data.tooltip}', name);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      expect(
        data.flagsCollection.isChecked == CheckedState.isTrue ||
            data.flagsCollection.isSelected == Tristate.isTrue,
        selected,
      );
    }
    handle.dispose();
  });

  group('the line stays inside the plot', () {
    /// Whether anything is painted in the 24 px margins right of and above the plot. The date labels below it may lean into the right one.
    Future<(bool, bool)> paintedMargins(
      WidgetTester tester, {
      Type chartType = LineChart,
    }) async {
      final chartRect = tester.getRect(find.byType(chartType));
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('screen')),
      );
      final background = AppTheme.light.scaffoldBackgroundColor.toARGB32();
      final pixels = (await tester.runAsync(() async {
        final image = await boundary.toImage();
        return (await image.toByteData())!;
      }))!;
      bool painted(Rect rect) {
        for (var y = rect.top.ceil(); y < rect.bottom.floor(); y++) {
          for (var x = rect.left.ceil(); x < rect.right.floor(); x++) {
            final rgba = pixels.getUint32(
              (y * _sePortrait.width.toInt() + x) * 4,
            );
            final argb = (rgba >> 8) | ((rgba & 0xff) << 24);
            if (argb != background) return true;
          }
        }
        return false;
      }

      return (
        painted(
          Rect.fromLTRB(
            chartRect.right + 2,
            chartRect.top,
            _sePortrait.width,
            chartRect.bottom - 70,
          ),
        ),
        painted(
          Rect.fromLTRB(
            chartRect.left + 60,
            chartRect.top - 20,
            chartRect.right,
            chartRect.top - 2,
          ),
        ),
      );
    }

    Widget screen() =>
        RepaintBoundary(key: const ValueKey('screen'), child: _wrap(chart()));

    testWidgets('when zoomed in', (tester) async {
      _setView(tester, _sePortrait);
      await tester.pumpWidget(screen());
      await tester.pumpAndSettle();
      FlClipData clip() =>
          tester.widget<LineChart>(find.byType(LineChart)).data.clipData;
      expect(clip().any, isFalse);

      final center = tester.getCenter(find.byType(LineChart));
      final a = await tester.startGesture(center - const Offset(20, 0));
      final b = await tester.startGesture(center + const Offset(20, 0));
      await a.moveBy(const Offset(-60, 0));
      await b.moveBy(const Offset(60, 0));
      await tester.pump();
      await a.up();
      await b.up();
      await tester.pumpAndSettle();

      expect(clip(), const FlClipData.all());
      expect(await paintedMargins(tester), (false, false));
    });

    testWidgets('marker labels move inside the plot while it is clipped', (
      tester,
    ) async {
      _setView(tester, _sePortrait);
      await FieldSettingsStorage(prefs).save(
        _channel,
        _field.id,
        const FieldChartSettings(markMin: true, markMax: true),
      );
      await tester.pumpWidget(_wrap(chart()));
      await tester.pumpAndSettle();
      List<Alignment> labels() => [
        for (final line
            in tester
                .widget<LineChart>(find.byType(LineChart))
                .data
                .extraLinesData
                .horizontalLines)
          line.label.alignment,
      ];
      expect(labels(), [Alignment.topRight, Alignment.bottomRight]);

      final center = tester.getCenter(find.byType(LineChart));
      final a = await tester.startGesture(center - const Offset(20, 0));
      final b = await tester.startGesture(center + const Offset(20, 0));
      await a.moveBy(const Offset(-60, 0));
      await b.moveBy(const Offset(60, 0));
      await tester.pump();
      await a.up();
      await b.up();
      await tester.pumpAndSettle();

      expect(labels(), [Alignment.bottomRight, Alignment.topRight]);
    });

    for (final (type, chartType) in [
      (ChartType.line, LineChart),
      (ChartType.column, BarChart),
    ]) {
      testWidgets('when a ${type.name} chart passes a manual Y max', (
        tester,
      ) async {
        _setView(tester, _sePortrait);
        await FieldSettingsStorage(
          prefs,
        ).save(_channel, _field.id, FieldChartSettings(type: type, yMax: 2));
        await tester.pumpWidget(screen());
        await tester.pumpAndSettle();

        expect(await paintedMargins(tester, chartType: chartType), (
          false,
          false,
        ));
      });
    }

    testWidgets('a column chart survives a manual Y min above the series', (
      tester,
    ) async {
      _setView(tester, _sePortrait);
      await FieldSettingsStorage(prefs).save(
        _channel,
        _field.id,
        const FieldChartSettings(
          type: ChartType.column,
          yMin: 50,
          markMax: true,
        ),
      );
      await tester.pumpWidget(_wrap(chart()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('a clamped column still reports its real value', (
      tester,
    ) async {
      _setView(tester, _sePortrait);
      await FieldSettingsStorage(prefs).save(
        _channel,
        _field.id,
        const FieldChartSettings(type: ChartType.column, yMin: 1.5, yMax: 2),
      );
      await tester.pumpWidget(_wrap(chart()));
      await tester.pumpAndSettle();

      final data = tester.widget<BarChart>(find.byType(BarChart)).data;
      final last = data.barGroups.last;
      final rod = last.barRods.single;
      expect((rod.fromY, rod.toY), (1.5, 2));
      expect(
        data.barTouchData.touchTooltipData
            .getTooltipItem(last, data.barGroups.length - 1, rod, 0)!
            .text,
        contains('3.00'),
      );
    });
  });

  for (final (name, size, padding) in [
    ('SE', _seLandscape, FakeViewPadding.zero),
    ('Pro Max', _proMaxLandscape, _proMaxLandscapePadding),
  ]) {
    testWidgets('$name landscape at accessibility text keeps the chart and '
        'table usable', (tester) async {
      _setView(tester, size, padding: padding, textScale: _accessibilityScale);
      await tester.pumpWidget(_wrap(chart()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // The axis labels take about 145 of this.
      expect(tester.getSize(find.byType(LineChart)).height, greaterThan(220));

      await tester.tap(find.byTooltip('Table view'));
      await tester.pumpAndSettle();
      await tester.drag(find.textContaining('Showing'), const Offset(0, -400));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('3.00').hitTestable(), findsOneWidget);
      expect(find.byTooltip('Next page').hitTestable(), findsOneWidget);
    });
  }

  testWidgets('landscape stays usable when big sizes scale less than text, as '
      'on Android 14', (tester) async {
    _setView(tester, const Size(640, 360));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light.copyWith(platform: TargetPlatform.android),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const _NonLinearScaler()),
          child: child!,
        ),
        home: chart(),
      ),
    );
    await tester.pumpAndSettle();
    final titles = tester
        .widget<LineChart>(find.byType(LineChart))
        .data
        .titlesData;
    expect(titles.leftTitles.sideTitles.reservedSize, 96);

    await tester.tap(find.byTooltip('Table view'));
    await tester.pumpAndSettle();
    await tester.drag(find.textContaining('Showing'), const Offset(0, -400));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('3.00').hitTestable(), findsOneWidget);
  });

  testWidgets('the chart does not scroll at the default text size in '
      'landscape', (tester) async {
    _setView(tester, _seLandscape);
    await tester.pumpWidget(_wrap(chart()));
    await tester.pumpAndSettle();

    final before = tester.getTopLeft(find.byType(LineChart));
    await tester.drag(find.byType(LineChart), const Offset(0, -100));
    await tester.pump();

    expect(tester.getTopLeft(find.byType(LineChart)), before);
  });

  testWidgets('channel detail shows whole values at accessibility text', (
    tester,
  ) async {
    _setView(tester, _sePortrait, textScale: _accessibilityScale);
    await tester.pumpWidget(_wrap(detail()));
    await tester.pumpAndSettle();

    final value = tester.renderObject<RenderParagraph>(find.text('3.00'));
    expect(
      value.size.height,
      greaterThanOrEqualTo(value.getMaxIntrinsicHeight(double.infinity)),
    );
  });

  for (final state in [
    PinnedEntryValue(),
    PinnedEntryError(ApiErrorCode.network),
  ]) {
    testWidgets('${state.runtimeType} row fits at accessibility text', (
      tester,
    ) async {
      _setView(tester, _sePortrait, textScale: _accessibilityScale);
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: PinnedSection(
              entries: [
                PinnedEntry(
                  channel: _channel,
                  pin: const PinnedField(
                    serverUrl: 'https://api.thingspeak.com',
                    channelId: 1,
                    fieldId: 1,
                  ),
                  snapshot: FieldSnapshot(
                    id: 1,
                    label: 'Temp',
                    value: 23.5,
                    valueAt: _now.subtract(const Duration(minutes: 13)),
                  ),
                  state: state,
                ),
              ],
              now: _now,
              onEdit: () {},
              onTap: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('23.50').hitTestable(), findsOneWidget);
    });
  }
}
