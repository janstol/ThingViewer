import 'package:thingviewer/storage/credential_store.dart';

class FakeCredentials implements CredentialStore {
  final values = <String, String>{};
  bool locked = false;
  bool failDelete = false;

  @override
  Future<void> add(String reference, String value) async {
    if (locked || values.containsKey(reference)) {
      throw StateError('unavailable');
    }
    values[reference] = value;
  }

  @override
  Future<String?> read(String reference) async {
    if (locked) throw StateError('locked');
    return values[reference];
  }

  @override
  Future<void> delete(String reference) async {
    if (failDelete || locked) throw StateError('locked');
    values.remove(reference);
  }
}
