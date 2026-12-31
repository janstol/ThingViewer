extension CheckedWrite on Future<bool> {
  Future<void> checked() async {
    if (!await this) throw StateError('Preference write failed');
  }
}
