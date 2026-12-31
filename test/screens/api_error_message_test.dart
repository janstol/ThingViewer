import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:thingviewer/api/thingspeak_api.dart';
import 'package:thingviewer/l10n/app_localizations.dart';
import 'package:thingviewer/models/channel.dart';
import 'package:thingviewer/screens/api_error_message.dart';

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('network guidance on $platform', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: platform),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const SizedBox.shrink(key: Key('host')),
        ),
      );
      final context = tester.element(find.byKey(const Key('host')));
      final strings = AppLocalizations.of(context)!;
      String message(String host, [ApiErrorCode code = ApiErrorCode.network]) =>
          apiErrorMessage(
            context,
            Channel(id: 1, serverUrl: 'https://$host/prefix', isPublic: true),
            code,
          );
      for (final host in [
        'sensor',
        'Sensor.LOCAL.',
        '10.0.0.1',
        '172.16.0.2',
        '172.31.255.255',
        '192.168.0.1:8080',
        '169.254.1.1',
        '[fe80::a]',
        '[fc00::1]',
        '[::ffff:192.168.1.1]',
      ]) {
        expect(
          message(host),
          platform == TargetPlatform.iOS
              ? strings.errorLocalNetwork
              : strings.errorNetwork,
          reason: host,
        );
      }
      for (final host in [
        'API.THINGSPEAK.COM.',
        '8.8.8.8',
        '172.32.0.1',
        '[2001:db8::1]',
      ]) {
        expect(message(host), strings.errorNetwork, reason: host);
      }
      expect(
        message('custom.example.org'),
        platform == TargetPlatform.iOS
            ? strings.errorCustomNetwork
            : strings.errorNetwork,
      );
      expect(message('sensor', ApiErrorCode.tls), strings.errorTls);
      expect(
        message('sensor', ApiErrorCode.credentials),
        strings.errorApiCredentials,
      );
      expect(
        message('sensor', ApiErrorCode.invalidResponse),
        strings.errorInvalidResponse,
      );
    });
  }
}
