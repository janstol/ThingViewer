import 'package:flutter/services.dart';

abstract interface class CredentialStore {
  Future<void> add(String reference, String value);
  Future<String?> read(String reference);
  Future<void> delete(String reference);
}

class KeychainStore implements CredentialStore {
  static const _channel = MethodChannel('thingviewer/credentials');

  @override
  Future<void> add(String reference, String value) => _channel
      .invokeMethod<void>('add', {'reference': reference, 'value': value});

  @override
  Future<String?> read(String reference) =>
      _channel.invokeMethod<String>('read', {'reference': reference});

  @override
  Future<void> delete(String reference) =>
      _channel.invokeMethod<void>('delete', {'reference': reference});
}
