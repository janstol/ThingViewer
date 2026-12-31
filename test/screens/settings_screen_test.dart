import 'dart:convert';

import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thingviewer/backup/backup_service.dart';
import 'package:thingviewer/l10n/app_localizations.dart';
import 'package:thingviewer/models/channel.dart';
import 'package:thingviewer/screens/settings/settings_notifier.dart';
import 'package:thingviewer/screens/settings/settings_screen.dart';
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

Widget _wrap(Widget child) => MaterialApp(
  theme: AppTheme.light,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: child,
);

Future<BackupService> _backupService() async {
  final prefs = await SharedPreferences.getInstance();
  return BackupService(
    ChannelStorage(prefs),
    SettingsStorage(prefs),
    FieldSettingsStorage(prefs),
    PinnedFieldsStorage(prefs),
  );
}

Future<PinnedFieldsStorage> _pinnedFieldsStorage() async {
  final prefs = await SharedPreferences.getInstance();
  return PinnedFieldsStorage(prefs);
}

Future<ChannelStorage> _channelStorage() async {
  final prefs = await SharedPreferences.getInstance();
  return ChannelStorage(prefs);
}

Future<FieldSettingsStorage> _fieldSettingsStorage() async {
  final prefs = await SharedPreferences.getInstance();
  return FieldSettingsStorage(prefs);
}

Future<ChannelSnapshotStorage> _channelSnapshotStorage() async {
  final prefs = await SharedPreferences.getInstance();
  return ChannelSnapshotStorage(prefs);
}

// PlatformFile is an abstract base class with no public constructor in
// file_picker 12 — this holds the name and bytes the tests need.
final class _FakePlatformFile extends PlatformFile {
  _FakePlatformFile({required this.name, required Uint8List bytes})
    : _bytes = bytes;

  @override
  final String name;
  final Uint8List _bytes;

  @override
  Uri get uri => Uri.file(name);

  @override
  XFile get xFile => XFile.fromData(_bytes, name: name);

  @override
  Future<int> length() async => _bytes.length;

  @override
  int? lengthSync() => _bytes.length;

  @override
  Future<Uint8List> readAsBytes() async => _bytes;

  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(_bytes);
}

// file_picker's static API delegates to FilePickerPlatform.instance, a
// swappable federated-plugin singleton — this fake lets tests drive the
// import/export flows without a real OS file dialog.
class _FakeFilePickerPlatform extends FilePickerPlatform
    with MockPlatformInterfaceMixin {
  PlatformFile? pickResult;
  Uri? savePath;
  Object? error;
  Uint8List? savedBytes;
  String? savedFileName;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    void Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    if (error != null) throw error!;
    return pickResult;
  }

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    if (error != null) throw error!;
    savedBytes = bytes;
    savedFileName = fileName;
    return savePath;
  }
}

Uint8List _backupBytes(List<Channel> channels) => Uint8List.fromList(
  utf8.encode(
    jsonEncode({
      'app': 'thingviewer',
      'version': 1,
      'channels': channels.map((c) => c.toJson()).toList(),
    }),
  ),
);

void main() {
  final mockApi = MockThingSpeakApi();

  testWidgets('tapping Theme opens the theme dialog', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsNotifier(
      SettingsStorage(await SharedPreferences.getInstance()),
    );

    await tester.pumpWidget(
      _wrap(
        SettingsScreen(
          settings: settings,
          channels: const [],
          api: mockApi,
          pinnedFieldsStorage: await _pinnedFieldsStorage(),
          channelStorage: await _channelStorage(),
          fieldSettingsStorage: await _fieldSettingsStorage(),
          channelSnapshotStorage: await _channelSnapshotStorage(),
          backupService: await _backupService(),
          onImported: () {},
        ),
      ),
    );
    await tester.tap(find.text('Theme'));
    await tester.pumpAndSettle();

    expect(find.text('Choose theme'), findsOneWidget);
  });

  testWidgets('selecting Dark calls setThemeMode', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsNotifier(
      SettingsStorage(await SharedPreferences.getInstance()),
    );
    expect(settings.themeMode, ThemeMode.system);

    await tester.pumpWidget(
      _wrap(
        SettingsScreen(
          settings: settings,
          channels: const [],
          api: mockApi,
          pinnedFieldsStorage: await _pinnedFieldsStorage(),
          channelStorage: await _channelStorage(),
          fieldSettingsStorage: await _fieldSettingsStorage(),
          channelSnapshotStorage: await _channelSnapshotStorage(),
          backupService: await _backupService(),
          onImported: () {},
        ),
      ),
    );
    await tester.tap(find.text('Theme'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();

    expect(settings.themeMode, ThemeMode.dark);
  });

  testWidgets('Start screen tile shows Channel list by default', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsNotifier(
      SettingsStorage(await SharedPreferences.getInstance()),
    );

    await tester.pumpWidget(
      _wrap(
        SettingsScreen(
          settings: settings,
          channels: const [_channel, _otherChannel],
          api: mockApi,
          pinnedFieldsStorage: await _pinnedFieldsStorage(),
          channelStorage: await _channelStorage(),
          fieldSettingsStorage: await _fieldSettingsStorage(),
          channelSnapshotStorage: await _channelSnapshotStorage(),
          backupService: await _backupService(),
          onImported: () {},
        ),
      ),
    );

    expect(find.text('Start screen'), findsOneWidget);
    expect(find.text('Channel list'), findsOneWidget);
  });

  testWidgets('Start screen dialog lists saved channels', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsNotifier(
      SettingsStorage(await SharedPreferences.getInstance()),
    );

    await tester.pumpWidget(
      _wrap(
        SettingsScreen(
          settings: settings,
          channels: const [_channel, _otherChannel],
          api: mockApi,
          pinnedFieldsStorage: await _pinnedFieldsStorage(),
          channelStorage: await _channelStorage(),
          fieldSettingsStorage: await _fieldSettingsStorage(),
          channelSnapshotStorage: await _channelSnapshotStorage(),
          backupService: await _backupService(),
          onImported: () {},
        ),
      ),
    );
    await tester.tap(find.text('Start screen'));
    await tester.pumpAndSettle();

    expect(find.text('Choose start screen'), findsOneWidget);
    expect(find.text('My Channel'), findsOneWidget);
    expect(find.text('Other Channel'), findsOneWidget);
  });

  testWidgets('selecting UTC offset calls setTimezoneDisplay', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsNotifier(
      SettingsStorage(await SharedPreferences.getInstance()),
    );
    expect(settings.timezoneDisplay, TimezoneDisplay.off);

    await tester.pumpWidget(
      _wrap(
        SettingsScreen(
          settings: settings,
          channels: const [],
          api: mockApi,
          pinnedFieldsStorage: await _pinnedFieldsStorage(),
          channelStorage: await _channelStorage(),
          fieldSettingsStorage: await _fieldSettingsStorage(),
          channelSnapshotStorage: await _channelSnapshotStorage(),
          backupService: await _backupService(),
          onImported: () {},
        ),
      ),
    );
    await tester.scrollUntilVisible(
      find.text('Timezone display'),
      100,
      scrollable: find.byType(Scrollable),
    );
    await tester.tap(find.text('Timezone display'));
    await tester.pumpAndSettle();

    expect(find.text('Choose timezone display'), findsOneWidget);

    await tester.tap(find.text('UTC offset'));
    await tester.pumpAndSettle();

    expect(settings.timezoneDisplay, TimezoneDisplay.offset);
  });

  testWidgets('shows a Source code tile in the Info section', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsNotifier(
      SettingsStorage(await SharedPreferences.getInstance()),
    );

    await tester.pumpWidget(
      _wrap(
        SettingsScreen(
          settings: settings,
          channels: const [],
          api: mockApi,
          pinnedFieldsStorage: await _pinnedFieldsStorage(),
          channelStorage: await _channelStorage(),
          fieldSettingsStorage: await _fieldSettingsStorage(),
          channelSnapshotStorage: await _channelSnapshotStorage(),
          backupService: await _backupService(),
          onImported: () {},
        ),
      ),
    );
    await tester.scrollUntilVisible(
      find.text('Source code'),
      100,
      scrollable: find.byType(Scrollable),
    );

    expect(find.text('Source code'), findsOneWidget);
  });

  testWidgets('selecting a channel calls setStartChannel', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsNotifier(
      SettingsStorage(await SharedPreferences.getInstance()),
    );

    await tester.pumpWidget(
      _wrap(
        SettingsScreen(
          settings: settings,
          channels: const [_channel, _otherChannel],
          api: mockApi,
          pinnedFieldsStorage: await _pinnedFieldsStorage(),
          channelStorage: await _channelStorage(),
          fieldSettingsStorage: await _fieldSettingsStorage(),
          channelSnapshotStorage: await _channelSnapshotStorage(),
          backupService: await _backupService(),
          onImported: () {},
        ),
      ),
    );
    await tester.tap(find.text('Start screen'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('My Channel'));
    await tester.pumpAndSettle();

    expect(settings.startChannel([_channel, _otherChannel]), _channel);
  });

  group('Backup section', () {
    testWidgets('renders a section header and both tiles', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsNotifier(
        SettingsStorage(await SharedPreferences.getInstance()),
      );

      await tester.pumpWidget(
        _wrap(
          SettingsScreen(
            settings: settings,
            channels: const [],
            api: mockApi,
            pinnedFieldsStorage: await _pinnedFieldsStorage(),
            channelStorage: await _channelStorage(),
            fieldSettingsStorage: await _fieldSettingsStorage(),
            channelSnapshotStorage: await _channelSnapshotStorage(),
            backupService: await _backupService(),
            onImported: () {},
          ),
        ),
      );
      await tester.scrollUntilVisible(
        find.text('Backup'),
        100,
        scrollable: find.byType(Scrollable),
      );
      expect(find.text('Backup'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Export'),
        100,
        scrollable: find.byType(Scrollable),
      );
      expect(find.text('Export'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Import'),
        100,
        scrollable: find.byType(Scrollable),
      );
      expect(find.text('Import'), findsOneWidget);
    });

    testWidgets('Export tile opens a mode dialog warning that the full backup '
        'includes API keys', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsNotifier(
        SettingsStorage(await SharedPreferences.getInstance()),
      );

      await tester.pumpWidget(
        _wrap(
          SettingsScreen(
            settings: settings,
            channels: const [],
            api: mockApi,
            pinnedFieldsStorage: await _pinnedFieldsStorage(),
            channelStorage: await _channelStorage(),
            fieldSettingsStorage: await _fieldSettingsStorage(),
            channelSnapshotStorage: await _channelSnapshotStorage(),
            backupService: await _backupService(),
            onImported: () {},
          ),
        ),
      );
      await tester.scrollUntilVisible(
        find.text('Export'),
        100,
        scrollable: find.byType(Scrollable),
      );
      await tester.tap(find.text('Export'));
      await tester.pumpAndSettle();

      expect(find.text('Export backup'), findsOneWidget);
      expect(find.text('Full backup'), findsOneWidget);
      expect(find.text('Without API keys'), findsOneWidget);
      expect(
        find.text(
          'This JSON file contains unencrypted read API keys. Anyone with the file can use them to read your private channels. Store it securely.',
        ),
        findsOneWidget,
      );
    });
  });

  group('Import/export with a faked file picker', () {
    late _FakeFilePickerPlatform fakePicker;

    setUp(() {
      fakePicker = _FakeFilePickerPlatform();
      FilePickerPlatform.instance = fakePicker;
    });

    testWidgets(
      'everything is selected by default, so Import merges the new channel',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final channelStorage = ChannelStorage(prefs);
        await channelStorage.saveChannels([_channel]);
        final settings = SettingsNotifier(SettingsStorage(prefs));
        fakePicker.pickResult = _FakePlatformFile(
          name: 'backup.json',
          bytes: _backupBytes([_otherChannel]),
        );

        await tester.pumpWidget(
          _wrap(
            SettingsScreen(
              settings: settings,
              channels: const [_channel],
              api: mockApi,
              pinnedFieldsStorage: await _pinnedFieldsStorage(),
              channelStorage: await _channelStorage(),
              fieldSettingsStorage: await _fieldSettingsStorage(),
              channelSnapshotStorage: await _channelSnapshotStorage(),
              backupService: BackupService(
                channelStorage,
                SettingsStorage(prefs),
                FieldSettingsStorage(prefs),
                PinnedFieldsStorage(prefs),
              ),
              onImported: () {},
            ),
          ),
        );
        await tester.scrollUntilVisible(
          find.text('Import'),
          100,
          scrollable: find.byType(Scrollable),
        );
        await tester.tap(find.text('Import'));
        await tester.pumpAndSettle();

        expect(find.text('Import backup'), findsOneWidget);
        final confirmButton = find.widgetWithText(FilledButton, 'Import');
        expect(tester.widget<FilledButton>(confirmButton).onPressed, isNotNull);

        await tester.tap(confirmButton);
        await tester.pumpAndSettle();

        expect(find.text('Backup imported'), findsOneWidget);
        expect(channelStorage.loadChannels(), [_channel, _otherChannel]);
      },
    );

    testWidgets(
      'removeChannelsNotInBackup drops a saved channel absent from the file',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final channelStorage = ChannelStorage(prefs);
        await channelStorage.saveChannels([_channel]);
        final settings = SettingsNotifier(SettingsStorage(prefs));
        fakePicker.pickResult = _FakePlatformFile(
          name: 'backup.json',
          bytes: _backupBytes([_otherChannel]),
        );

        await tester.pumpWidget(
          _wrap(
            SettingsScreen(
              settings: settings,
              channels: const [_channel],
              api: mockApi,
              pinnedFieldsStorage: await _pinnedFieldsStorage(),
              channelStorage: await _channelStorage(),
              fieldSettingsStorage: await _fieldSettingsStorage(),
              channelSnapshotStorage: await _channelSnapshotStorage(),
              backupService: BackupService(
                channelStorage,
                SettingsStorage(prefs),
                FieldSettingsStorage(prefs),
                PinnedFieldsStorage(prefs),
              ),
              onImported: () {},
            ),
          ),
        );
        await tester.scrollUntilVisible(
          find.text('Import'),
          100,
          scrollable: find.byType(Scrollable),
        );
        await tester.tap(find.text('Import'));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Remove channels not in this backup'),
          100,
          scrollable: find.byType(Scrollable),
        );
        await tester.tap(find.text('Remove channels not in this backup'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Import'));
        await tester.pumpAndSettle();

        expect(channelStorage.loadChannels(), [_otherChannel]);
      },
    );

    testWidgets('import preview warns about channels missing an API key', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsNotifier(
        SettingsStorage(await SharedPreferences.getInstance()),
      );
      const keylessPrivateChannel = Channel(
        id: 9,
        serverUrl: 'https://api.thingspeak.com',
        isPublic: false,
        name: 'Keyless Channel',
      );
      fakePicker.pickResult = _FakePlatformFile(
        name: 'backup.json',
        bytes: _backupBytes([keylessPrivateChannel]),
      );

      await tester.pumpWidget(
        _wrap(
          SettingsScreen(
            settings: settings,
            channels: const [],
            api: mockApi,
            pinnedFieldsStorage: await _pinnedFieldsStorage(),
            channelStorage: await _channelStorage(),
            fieldSettingsStorage: await _fieldSettingsStorage(),
            channelSnapshotStorage: await _channelSnapshotStorage(),
            backupService: await _backupService(),
            onImported: () {},
          ),
        ),
      );
      await tester.scrollUntilVisible(
        find.text('Import'),
        100,
        scrollable: find.byType(Scrollable),
      );
      await tester.tap(find.text('Import'));
      await tester.pumpAndSettle();

      expect(
        find.text('Needs an API key re-entered after importing'),
        findsOneWidget,
      );
    });

    testWidgets(
      'import preview does not warn about a channel that already has a '
      'saved key',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        const savedPrivateChannel = Channel(
          id: 9,
          serverUrl: 'https://api.thingspeak.com',
          isPublic: false,
          apiKey: 'secret-key',
          name: 'Keyless Channel',
        );
        await ChannelStorage(prefs).saveChannels([savedPrivateChannel]);
        final settings = SettingsNotifier(SettingsStorage(prefs));
        const keylessIncoming = Channel(
          id: 9,
          serverUrl: 'https://api.thingspeak.com',
          isPublic: false,
          name: 'Keyless Channel',
        );
        fakePicker.pickResult = _FakePlatformFile(
          name: 'backup.json',
          bytes: _backupBytes([keylessIncoming]),
        );

        await tester.pumpWidget(
          _wrap(
            SettingsScreen(
              settings: settings,
              channels: const [savedPrivateChannel],
              api: mockApi,
              pinnedFieldsStorage: await _pinnedFieldsStorage(),
              channelStorage: await _channelStorage(),
              fieldSettingsStorage: await _fieldSettingsStorage(),
              channelSnapshotStorage: await _channelSnapshotStorage(),
              backupService: BackupService(
                ChannelStorage(prefs),
                SettingsStorage(prefs),
                FieldSettingsStorage(prefs),
                PinnedFieldsStorage(prefs),
              ),
              onImported: () {},
            ),
          ),
        );
        await tester.scrollUntilVisible(
          find.text('Import'),
          100,
          scrollable: find.byType(Scrollable),
        );
        await tester.tap(find.text('Import'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Needs an API key'), findsNothing);
      },
    );

    testWidgets('a malformed backup file shows an error and no dialog', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsNotifier(
        SettingsStorage(await SharedPreferences.getInstance()),
      );
      fakePicker.pickResult = _FakePlatformFile(
        name: 'backup.json',
        bytes: Uint8List.fromList(utf8.encode('not json')),
      );

      await tester.pumpWidget(
        _wrap(
          SettingsScreen(
            settings: settings,
            channels: const [],
            api: mockApi,
            pinnedFieldsStorage: await _pinnedFieldsStorage(),
            channelStorage: await _channelStorage(),
            fieldSettingsStorage: await _fieldSettingsStorage(),
            channelSnapshotStorage: await _channelSnapshotStorage(),
            backupService: await _backupService(),
            onImported: () {},
          ),
        ),
      );
      await tester.scrollUntilVisible(
        find.text('Import'),
        100,
        scrollable: find.byType(Scrollable),
      );
      await tester.tap(find.text('Import'));
      await tester.pumpAndSettle();

      expect(
        find.text('This backup file is corrupted or unreadable.'),
        findsOneWidget,
      );
      expect(find.text('Import backup'), findsNothing);
    });

    testWidgets('Export shows a success snackbar once a save path is chosen', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsNotifier(
        SettingsStorage(await SharedPreferences.getInstance()),
      );
      fakePicker.savePath = Uri.file('/tmp/backup.json');

      await tester.pumpWidget(
        _wrap(
          SettingsScreen(
            settings: settings,
            channels: const [],
            api: mockApi,
            pinnedFieldsStorage: await _pinnedFieldsStorage(),
            channelStorage: await _channelStorage(),
            fieldSettingsStorage: await _fieldSettingsStorage(),
            channelSnapshotStorage: await _channelSnapshotStorage(),
            backupService: await _backupService(),
            onImported: () {},
          ),
        ),
      );
      await tester.scrollUntilVisible(
        find.text('Export'),
        100,
        scrollable: find.byType(Scrollable),
      );
      await tester.tap(find.text('Export'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Export'));
      await tester.pumpAndSettle();

      expect(find.text('Backup saved'), findsOneWidget);
      expect(fakePicker.savedFileName, contains('thingviewer-backup-'));
      expect(fakePicker.savedFileName, isNot(contains('-no-keys')));
    });

    testWidgets('Export shows nothing when the save dialog is cancelled', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsNotifier(
        SettingsStorage(await SharedPreferences.getInstance()),
      );
      fakePicker.savePath = null;

      await tester.pumpWidget(
        _wrap(
          SettingsScreen(
            settings: settings,
            channels: const [],
            api: mockApi,
            pinnedFieldsStorage: await _pinnedFieldsStorage(),
            channelStorage: await _channelStorage(),
            fieldSettingsStorage: await _fieldSettingsStorage(),
            channelSnapshotStorage: await _channelSnapshotStorage(),
            backupService: await _backupService(),
            onImported: () {},
          ),
        ),
      );
      await tester.scrollUntilVisible(
        find.text('Export'),
        100,
        scrollable: find.byType(Scrollable),
      );
      await tester.tap(find.text('Export'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Export'));
      await tester.pumpAndSettle();

      expect(find.text('Backup saved'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Export dialog cancel closes without saving', (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsNotifier(
        SettingsStorage(await SharedPreferences.getInstance()),
      );
      fakePicker.savePath = Uri.file('/tmp/backup.json');

      await tester.pumpWidget(
        _wrap(
          SettingsScreen(
            settings: settings,
            channels: const [],
            api: mockApi,
            pinnedFieldsStorage: await _pinnedFieldsStorage(),
            channelStorage: await _channelStorage(),
            fieldSettingsStorage: await _fieldSettingsStorage(),
            channelSnapshotStorage: await _channelSnapshotStorage(),
            backupService: await _backupService(),
            onImported: () {},
          ),
        ),
      );
      await tester.scrollUntilVisible(
        find.text('Export'),
        100,
        scrollable: find.byType(Scrollable),
      );
      await tester.tap(find.text('Export'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Backup saved'), findsNothing);
      expect(fakePicker.savedBytes, isNull);
    });

    testWidgets(
      'picking Without API keys saves keyless bytes with a -no-keys filename',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final channelStorage = ChannelStorage(prefs);
        await channelStorage.saveChannels([
          const Channel(
            id: 5,
            serverUrl: 'https://api.thingspeak.com',
            isPublic: false,
            apiKey: 'secret-key',
            name: 'Private Channel',
          ),
        ]);
        final settings = SettingsNotifier(SettingsStorage(prefs));
        fakePicker.savePath = Uri.file('/tmp/backup.json');

        await tester.pumpWidget(
          _wrap(
            SettingsScreen(
              settings: settings,
              channels: const [],
              api: mockApi,
              pinnedFieldsStorage: await _pinnedFieldsStorage(),
              channelStorage: await _channelStorage(),
              fieldSettingsStorage: await _fieldSettingsStorage(),
              channelSnapshotStorage: await _channelSnapshotStorage(),
              backupService: BackupService(
                channelStorage,
                SettingsStorage(prefs),
                FieldSettingsStorage(prefs),
                PinnedFieldsStorage(prefs),
              ),
              onImported: () {},
            ),
          ),
        );
        await tester.scrollUntilVisible(
          find.text('Export'),
          100,
          scrollable: find.byType(Scrollable),
        );
        await tester.tap(find.text('Export'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Without API keys'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(TextButton, 'Export'));
        await tester.pumpAndSettle();

        expect(find.text('Backup saved'), findsOneWidget);
        expect(fakePicker.savedFileName, contains('-no-keys'));
        final savedJson =
            jsonDecode(utf8.decode(fakePicker.savedBytes!))
                as Map<String, dynamic>;
        expect(savedJson['apiKeysExcluded'], isTrue);
        final channelsJson = savedJson['channels'] as List<dynamic>;
        expect(
          (channelsJson.single as Map<String, dynamic>).containsKey('apiKey'),
          isFalse,
        );
      },
    );

    testWidgets('Export shows an error snackbar when the picker throws', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsNotifier(
        SettingsStorage(await SharedPreferences.getInstance()),
      );
      fakePicker.error = PlatformException(code: 'ENTITLEMENT_REQUIRED_WRITE');

      await tester.pumpWidget(
        _wrap(
          SettingsScreen(
            settings: settings,
            channels: const [],
            api: mockApi,
            pinnedFieldsStorage: await _pinnedFieldsStorage(),
            channelStorage: await _channelStorage(),
            fieldSettingsStorage: await _fieldSettingsStorage(),
            channelSnapshotStorage: await _channelSnapshotStorage(),
            backupService: await _backupService(),
            onImported: () {},
          ),
        ),
      );
      await tester.scrollUntilVisible(
        find.text('Export'),
        100,
        scrollable: find.byType(Scrollable),
      );
      await tester.tap(find.text('Export'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Export'));
      await tester.pumpAndSettle();

      expect(find.text("Couldn't open the file picker."), findsOneWidget);
    });

    testWidgets(
      'Import shows an error snackbar and no dialog when the picker throws',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        SharedPreferences.setMockInitialValues({});
        final settings = SettingsNotifier(
          SettingsStorage(await SharedPreferences.getInstance()),
        );
        fakePicker.error = PlatformException(code: 'ENTITLEMENT_NOT_FOUND');

        await tester.pumpWidget(
          _wrap(
            SettingsScreen(
              settings: settings,
              channels: const [],
              api: mockApi,
              pinnedFieldsStorage: await _pinnedFieldsStorage(),
              channelStorage: await _channelStorage(),
              fieldSettingsStorage: await _fieldSettingsStorage(),
              channelSnapshotStorage: await _channelSnapshotStorage(),
              backupService: await _backupService(),
              onImported: () {},
            ),
          ),
        );
        await tester.scrollUntilVisible(
          find.text('Import'),
          100,
          scrollable: find.byType(Scrollable),
        );
        await tester.tap(find.text('Import'));
        await tester.pumpAndSettle();

        expect(find.text("Couldn't open the file picker."), findsOneWidget);
        expect(find.text('Import backup'), findsNothing);
      },
    );
  });
}
