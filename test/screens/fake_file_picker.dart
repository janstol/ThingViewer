import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

enum SaveOutcome { saved, cancelled, failed }

FakeFilePickerPlatform installFilePicker({SaveOutcome? outcome}) {
  final original = FilePickerPlatform.instance;
  final picker = FakeFilePickerPlatform();
  FilePickerPlatform.instance = picker;
  addTearDown(() => FilePickerPlatform.instance = original);
  if (outcome == SaveOutcome.saved) picker.savePath = Uri.file('/export');
  if (outcome == SaveOutcome.failed) {
    picker.error = PlatformException(code: 'unavailable');
  }
  return picker;
}

final class FakePlatformFile extends PlatformFile {
  FakePlatformFile({
    required this.name,
    required Uint8List bytes,
    this.readError,
  }) : _bytes = bytes;

  @override
  final String name;
  final Uint8List _bytes;
  final Exception? readError;
  bool cleared = false;

  @override
  Uri get uri => Uri.file(name);

  @override
  XFile get xFile => XFile.fromData(_bytes, name: name);

  @override
  Future<int> length() async => _bytes.length;

  @override
  int? lengthSync() => _bytes.length;

  @override
  Future<Uint8List> readAsBytes() async {
    if (cleared) throw const FormatException('Temporary copy is gone');
    if (readError case final error?) throw error;
    return _bytes;
  }

  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(_bytes);
}

class FakeFilePickerPlatform extends FilePickerPlatform
    with MockPlatformInterfaceMixin {
  PlatformFile? pickResult;
  Uri? savePath;
  Object? error;
  Uint8List? savedBytes;
  String? savedFileName;
  String? savedMimeType;
  int clearCount = 0;
  Object? clearError;

  @override
  Future<void> clearTemporaryFiles() async {
    clearCount++;
    if (pickResult case final FakePlatformFile file) file.cleared = true;
    if (clearError != null) throw clearError!;
  }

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
    savedMimeType = mimeType;
    savedBytes = bytes;
    savedFileName = fileName;
    return savePath;
  }
}
