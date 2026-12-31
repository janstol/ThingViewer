import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:thingviewer/api/thingspeak_api.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:thingviewer/l10n/app_localizations.dart';
import 'package:thingviewer/models/channel.dart';
import 'package:thingviewer/models/channel_settings.dart';
import 'package:thingviewer/screens/channel_add/channel_add_screen.dart';

import 'channel_detail_notifier_test.mocks.dart';

const _existing = Channel(
  id: 1,
  serverUrl: 'https://api.thingspeak.com',
  isPublic: true,
  name: 'Existing',
);

const _other = Channel(
  id: 2,
  serverUrl: 'https://api.thingspeak.com',
  isPublic: true,
  name: 'Other',
);

Widget _wrap(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: child,
);

// Simulates the opaque 3-button nav bar Android reserves at the bottom of
// the window once the app draws edge-to-edge (Android 15+ / API 35+).
Widget _wrapWithBottomInset(Widget child, double bottom) => MaterialApp(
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

Future<void> _tapSave(WidgetTester tester) async {
  await tester.tap(find.text('Save'));
  await tester.pumpAndSettle();
}

void main() {
  late MockThingSpeakApi mockApi;

  setUp(() {
    mockApi = MockThingSpeakApi();
  });

  testWidgets('editing the server clears the private key before validation', (
    tester,
  ) async {
    final channel = _existing.copyWith(isPublic: false, apiKey: 'sentinel');
    await tester.pumpWidget(
      _wrap(ChannelAddScreen(api: mockApi, initialChannel: channel)),
    );
    await tester.enterText(
      find.byType(TextFormField).first,
      'https://other.invalid',
    );
    await tester.ensureVisible(find.text('Save'));
    await _tapSave(tester);
    expect(
      find.text('API key is required for private channels'),
      findsOneWidget,
    );
    verifyNever(mockApi.readChannel(any));
  });

  testWidgets('private edits retain the key for retry and hide echoed URLs', (
    tester,
  ) async {
    const key = 'synthetic+/=';
    final channel = _existing.copyWith(
      serverUrl: 'https://sensor.local',
      isPublic: false,
      apiKey: key,
    );
    var attempts = 0;
    final client = MockClient((request) async {
      if (!request.url.path.endsWith('feeds.json')) {
        return http.Response('{}', 200);
      }
      expect(request.url.queryParameters['api_key'], key);
      if (++attempts == 1) throw http.ClientException(key, request.url);
      return http.Response('{"error":"${request.url} $key"}', 200);
    });
    addTearDown(client.close);
    await tester.pumpWidget(
      _wrap(
        Theme(
          data: ThemeData(platform: TargetPlatform.iOS),
          child: ChannelAddScreen(
            api: ThingSpeakApi(client),
            initialChannel: channel,
          ),
        ),
      ),
    );
    await tester.ensureVisible(find.text('Save'));
    await _tapSave(tester);
    expect(find.textContaining('Local Network'), findsOneWidget);
    await tester.ensureVisible(find.text('Save'));
    await _tapSave(tester);
    expect(attempts, 2);
    expect(find.text('An error occurred.'), findsOneWidget);
    final keyField = tester.widget<EditableText>(find.text(key));
    expect(keyField.obscureText, isTrue);
    for (final label in tester.widgetList<Text>(find.byType(Text))) {
      expect(label.data, isNot(contains('synthetic')));
    }
    expect(find.textContaining('api_key='), findsNothing);
  });

  testWidgets('shows an error for an empty server URL', (tester) async {
    await tester.pumpWidget(_wrap(ChannelAddScreen(api: mockApi)));
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Server URL'),
      '',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Channel ID'),
      '1',
    );
    await _tapSave(tester);

    expect(find.text('Enter a server URL'), findsOneWidget);
  });

  testWidgets('shows an error for an invalid server URL', (tester) async {
    await tester.pumpWidget(_wrap(ChannelAddScreen(api: mockApi)));
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Server URL'),
      'not-a-url',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Channel ID'),
      '1',
    );
    await _tapSave(tester);

    expect(find.text('Enter a valid server URL'), findsOneWidget);
  });

  testWidgets('shows an error for an invalid channel ID', (tester) async {
    await tester.pumpWidget(_wrap(ChannelAddScreen(api: mockApi)));
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Channel ID'),
      'abc',
    );
    await _tapSave(tester);

    expect(find.text('Enter a valid channel ID'), findsOneWidget);
  });

  testWidgets('shows the Read API Key label and helper for private channels', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(ChannelAddScreen(api: mockApi)));
    await tester.tap(find.text('Private'));
    await tester.pumpAndSettle();

    expect(find.text('Read API Key'), findsOneWidget);
    expect(
      find.text(
        "Required for private channels. Find it on the channel's API Keys tab on ThingSpeak.",
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'shows a duplicate-channel error when the api returns an existing channel',
    (tester) async {
      when(mockApi.readChannel(any)).thenAnswer((_) async => _existing);

      await tester.pumpWidget(
        _wrap(
          ChannelAddScreen(api: mockApi, existingChannels: const [_existing]),
        ),
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Channel ID'),
        '1',
      );
      await _tapSave(tester);

      expect(
        find.text('This channel is already in your list.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('prefills fields from initialChannel and titles as Edit', (
    tester,
  ) async {
    const initial = Channel(
      id: 42,
      serverUrl: 'https://example.com',
      isPublic: false,
      apiKey: 'secret-key',
      name: 'My Channel',
    );

    await tester.pumpWidget(
      _wrap(ChannelAddScreen(api: mockApi, initialChannel: initial)),
    );

    expect(find.text('Edit Channel'), findsOneWidget);
    expect(find.text('https://example.com'), findsOneWidget);
    expect(find.text('42'), findsOneWidget);
    expect(find.text('secret-key'), findsOneWidget);
  });

  testWidgets('the API key is hidden until the eye button is tapped', (
    tester,
  ) async {
    final initial = _existing.copyWith(isPublic: false, apiKey: 'secret-key');
    await tester.pumpWidget(
      _wrap(ChannelAddScreen(api: mockApi, initialChannel: initial)),
    );

    bool obscured() => tester
        .widget<EditableText>(
          find.descendant(
            of: find.widgetWithText(TextFormField, 'Read API Key'),
            matching: find.byType(EditableText),
          ),
        )
        .obscureText;

    expect(obscured(), isTrue);

    await tester.tap(find.byTooltip('Show API key'));
    await tester.pump();

    expect(obscured(), isFalse);
    expect(find.byTooltip('Hide API key'), findsOneWidget);
  });

  testWidgets('editing keeps the channel settings', (tester) async {
    const settings = ChannelSettings(rememberRange: true);
    final initial = _existing.copyWith(settings: settings);
    when(mockApi.readChannel(any)).thenAnswer((_) async => _existing);
    await tester.pumpWidget(
      _wrap(ChannelAddScreen(api: mockApi, initialChannel: initial)),
    );
    await _tapSave(tester);

    final sent =
        verify(mockApi.readChannel(captureAny)).captured.single as Channel;
    expect(sent.settings, settings);
  });

  testWidgets('duplicate check exempts the channel being edited from itself', (
    tester,
  ) async {
    when(mockApi.readChannel(any)).thenAnswer((_) async => _existing);
    await tester.pumpWidget(
      _wrap(
        ChannelAddScreen(
          api: mockApi,
          existingChannels: const [_existing, _other],
          initialChannel: _existing,
        ),
      ),
    );
    await _tapSave(tester);

    expect(find.text('This channel is already in your list.'), findsNothing);
  });

  testWidgets(
    'the Save button clears the simulated nav bar inset when scrolled into view',
    (tester) async {
      // Short enough that the form overflows the viewport and needs scrolling.
      tester.view.physicalSize = const Size(400, 500);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const bottomInset = 48.0;

      await tester.pumpWidget(
        _wrapWithBottomInset(ChannelAddScreen(api: mockApi), bottomInset),
      );
      await tester.pumpAndSettle();

      final saveButton = find.widgetWithText(FilledButton, 'Save');
      await tester.dragUntilVisible(
        saveButton,
        find.byType(Scrollable),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();

      final saveRect = tester.getRect(saveButton);
      expect(
        saveRect.bottom,
        lessThanOrEqualTo(500 - bottomInset),
        reason: 'Save button must not sit under the simulated nav bar',
      );
    },
  );

  testWidgets(
    'duplicate check still trips when editing into a different saved channel',
    (tester) async {
      when(mockApi.readChannel(any)).thenAnswer((_) async => _other);
      await tester.pumpWidget(
        _wrap(
          ChannelAddScreen(
            api: mockApi,
            existingChannels: const [_existing, _other],
            initialChannel: _existing,
          ),
        ),
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Channel ID'),
        '2',
      );
      await _tapSave(tester);

      expect(
        find.text('This channel is already in your list.'),
        findsOneWidget,
      );
    },
  );
}
