import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../api/thingspeak_api.dart';
import '../l10n/app_localizations.dart';
import '../models/channel.dart';

String apiErrorMessage(
  BuildContext context,
  Channel channel,
  ApiErrorCode code, {
  String? serverMessage,
  bool detail = false,
}) {
  final strings = AppLocalizations.of(context)!;
  return switch (code) {
    ApiErrorCode.network =>
      !kIsWeb && Theme.of(context).platform == TargetPlatform.iOS
          ? _iosNetworkMessage(strings, channel.serverUrl)
          : strings.errorNetwork,
    ApiErrorCode.tls => strings.errorTls,
    ApiErrorCode.credentials =>
      detail ? strings.errorApiCredentialsDetail : strings.errorApiCredentials,
    ApiErrorCode.invalidResponse => strings.errorInvalidResponse,
    ApiErrorCode.general => serverMessage ?? strings.errorGeneral,
  };
}

String _iosNetworkMessage(AppLocalizations strings, String serverUrl) {
  final host = ThingSpeakApi.parseServerUrl(
    serverUrl,
  )?.host.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
  if (host == null || host == 'api.thingspeak.com') return strings.errorNetwork;
  if (host.contains(':')) {
    final bytes = Uri.parseIPv6Address(host.split('%').first);
    if (bytes.take(10).every((b) => b == 0) &&
        bytes[10] == 255 &&
        bytes[11] == 255) {
      return _ipv4Message(strings, bytes.sublist(12));
    }
    final local =
        (bytes[0] & 0xfe) == 0xfc ||
        (bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80);
    return local ? strings.errorLocalNetwork : strings.errorNetwork;
  }
  if (RegExp(r'^\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}$').hasMatch(host)) {
    return _ipv4Message(strings, host.split('.').map(int.parse).toList());
  }
  if (!host.contains('.') || host.endsWith('.local')) {
    return strings.errorLocalNetwork;
  }
  return strings.errorCustomNetwork;
}

String _ipv4Message(AppLocalizations strings, List<int> bytes) {
  final local =
      bytes[0] == 10 ||
      (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) ||
      (bytes[0] == 192 && bytes[1] == 168) ||
      (bytes[0] == 169 && bytes[1] == 254);
  return local ? strings.errorLocalNetwork : strings.errorNetwork;
}
