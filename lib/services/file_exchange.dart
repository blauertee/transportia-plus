import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';

/// A file the rider picked: its name as their file manager showed it, and
/// what it holds.
class PickedFile {
  const PickedFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

/// Files in and out of the app: the system's file picker to bring one in,
/// its share sheet to hand one to another app or save it. Replaced in
/// tests.
class FileExchange {
  const FileExchange();

  /// Anything bigger is no file of places or backup this app wrote, and
  /// would only be read into memory to be refused.
  static const int maxBytes = 20 * 1024 * 1024;

  /// The file the rider picks, or null when they back out.
  ///
  /// Any type is offered: Android knows few of these formats by their
  /// MIME type, so filtering on it would hide the very files asked for.
  /// Throws [FileTooLarge] past [maxBytes].
  Future<PickedFile?> pick() async {
    final result = await FilePicker.pickFiles(withData: true);
    final file = result?.files.firstOrNull;
    if (file == null) return null;
    if (file.size > maxBytes) throw const FileTooLarge();
    final bytes = file.bytes;
    if (bytes == null) return null;
    return PickedFile(name: file.name, bytes: bytes);
  }

  /// Offers [bytes] as a file named [fileName] to the share sheet.
  Future<void> share({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
  }) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, mimeType: mimeType, name: fileName)],
        fileNameOverrides: [fileName],
      ),
    );
  }
}

/// The picked file is larger than [FileExchange.maxBytes].
class FileTooLarge implements Exception {
  const FileTooLarge();
}
