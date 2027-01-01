import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../backup/backup_service.dart';
import '../../backup/import_plan.dart';
import '../../l10n/app_localizations.dart';
import '../import_preview/import_preview_screen.dart';
import 'settings_notifier.dart';

/// Runs the pick-file → parse → preview → apply flow for importing a
/// backup. Shared by the settings screen's import tile and the recovery
/// screen, which both need the exact same flow. Returns whether an import
/// actually happened, so the caller knows whether to refresh its state.
Future<bool> runBackupImport(
  BuildContext context,
  BackupService backupService,
  SettingsNotifier settings,
) async {
  final l10n = AppLocalizations.of(context)!;
  final PlatformFile? file;
  try {
    file = await FilePicker.pickFile(type: FileType.any);
  } on PlatformException {
    if (!context.mounted) return false;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l10n.backupErrorFilePicker)));
    return false;
  }
  if (file == null) return false;
  final fileName = file.name;
  final String json;
  try {
    json = utf8.decode(await file.readAsBytes());
  } on Exception {
    if (!context.mounted) return false;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l10n.backupErrorMalformed)));
    return false;
  } finally {
    await _clearPickedCopy();
  }

  final BackupContents contents;
  try {
    contents = backupService.parse(json);
  } on BackupException catch (e) {
    if (!context.mounted) return false;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(_errorMessage(l10n, e))));
    return false;
  }

  final plan = backupService.planImport(contents);
  if (!context.mounted) return false;
  final selection = await Navigator.of(context).push<ImportSelection>(
    MaterialPageRoute(
      builder: (_) => ImportPreviewScreen(
        plan: plan,
        fileName: fileName,
        settings: settings,
      ),
    ),
  );
  if (selection == null || !context.mounted) return false;

  try {
    await backupService.applyImport(contents, selection);
  } on BackupException catch (e) {
    if (!context.mounted) return false;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          e.type == BackupErrorType.rollback
              ? l10n.rollbackFailed
              : l10n.backupImportFailed,
        ),
      ),
    );
    return false;
  }
  if (!context.mounted) return true;
  ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(l10n.backupImportSuccess)));
  return true;
}

String _errorMessage(AppLocalizations l10n, BackupException e) {
  switch (e.type) {
    case BackupErrorType.notABackup:
      return l10n.backupErrorNotABackup;
    case BackupErrorType.newerVersion:
      return l10n.backupErrorNewerVersion;
    case BackupErrorType.rollback:
      return l10n.rollbackFailed;
    case BackupErrorType.missingKey:
      return l10n.backupMissingKey;
    case BackupErrorType.unsafeUrl:
      return l10n.backupUnsafeUrl;
    case BackupErrorType.malformed:
      return l10n.backupErrorMalformed;
  }
}

/// The mobile pickers leave a copy of the picked file in the app's temporary folder, and a full backup holds API keys in plain text.
Future<void> _clearPickedCopy() async {
  try {
    await FilePicker.clearTemporaryFiles();
  } on Exception {
    // The import can go on. The next one tries again.
  }
}
