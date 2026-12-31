import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api/thingspeak_api.dart';
import 'app.dart';
import 'backup/backup_service.dart';
import 'l10n/app_localizations.dart';
import 'migration/migration_service.dart';
import 'storage/channel_snapshot_storage.dart';
import 'storage/channel_storage.dart';
import 'storage/credential_store.dart';
import 'storage/field_settings_storage.dart';
import 'storage/pinned_fields_storage.dart';
import 'storage/settings_storage.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final prefs = await SharedPreferences.getInstance();
  final channelStorage = await openChannelStorage(prefs);
  if (channelStorage == null) {
    runApp(StorageRetry(onRetry: main));
    return;
  }
  final api = ThingSpeakApi(http.Client());

  final settingsStorage = SettingsStorage(prefs);
  final fieldSettingsStorage = FieldSettingsStorage(prefs);
  final pinnedFieldsStorage = PinnedFieldsStorage(prefs);
  final channelSnapshotStorage = ChannelSnapshotStorage(prefs);
  final backupService = BackupService(
    channelStorage,
    settingsStorage,
    fieldSettingsStorage,
    pinnedFieldsStorage,
    appVersion: () async => (await PackageInfo.fromPlatform()).version,
  );

  runApp(
    App(
      api: api,
      channelStorage: channelStorage,
      settingsStorage: settingsStorage,
      fieldSettingsStorage: fieldSettingsStorage,
      pinnedFieldsStorage: pinnedFieldsStorage,
      channelSnapshotStorage: channelSnapshotStorage,
      backupService: backupService,
    ),
  );
}

Future<ChannelStorage?> openChannelStorage(
  SharedPreferences prefs, {
  CredentialStore? credentials,
}) async {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
    try {
      return await ChannelStorage.secure(prefs, credentials ?? KeychainStore());
    } catch (_) {
      return null;
    }
  }
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    await MigrationService(prefs).run();
  }
  return ChannelStorage(prefs);
}

class StorageRetry extends StatefulWidget {
  final Future<void> Function() onRetry;
  const StorageRetry({super.key, required this.onRetry});

  @override
  State<StorageRetry> createState() => _StorageRetryState();
}

class _StorageRetryState extends State<StorageRetry> {
  bool busy = false;

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Builder(
              builder: (context) {
                final l10n = AppLocalizations.of(context)!;
                return Column(
                  children: [
                    Text(l10n.storageUnavailable),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: busy
                          ? null
                          : () async {
                              setState(() => busy = true);
                              await widget.onRetry();
                              if (mounted) setState(() => busy = false);
                            },
                      child: Text(l10n.retry),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
}
