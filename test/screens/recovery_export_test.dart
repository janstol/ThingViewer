import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thingviewer/l10n/app_localizations.dart';
import 'package:thingviewer/screens/recovery/recovery_screen.dart';
import 'package:thingviewer/theme.dart';

import 'fake_file_picker.dart';

void main() {
  for (final outcome in SaveOutcome.values) {
    testWidgets('Raw recovery export: ${outcome.name}', (tester) async {
      final picker = installFilePicker(outcome: outcome);
      const raw = '{"broken":"ž';
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: SizedBox()),
        ),
      );
      final result = saveCorruptRaw(
        tester.element(find.byType(Scaffold)),
        'channels',
        raw,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Save raw data'));
      await tester.pumpAndSettle();
      await result;

      expect(
        find.text('Raw data saved'),
        outcome == SaveOutcome.saved ? findsOneWidget : findsNothing,
      );
      expect(
        find.text("Couldn't open the file picker."),
        outcome == SaveOutcome.failed ? findsOneWidget : findsNothing,
      );
      if (outcome == SaveOutcome.failed) return;
      expect(picker.savedMimeType, 'application/json');
      expect(
        picker.savedFileName,
        matches(r'^thingviewer-corrupt-channels-\d{4}-\d{2}-\d{2}\.json$'),
      );
      expect(picker.savedBytes, utf8.encode(raw));
    });
  }
}
