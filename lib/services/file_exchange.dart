import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';

import '../utils/file_too_large.dart';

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

  /// The file the rider picks, or null when they back out.
  ///
  /// Any type is offered: Android knows few of these formats by their
  /// MIME type, so filtering on it would hide the very files asked for.
  /// Throws [FileTooLarge] past [FileTooLarge.limitBytes].
  Future<PickedFile?> pick() async {
    // A stream, not withData: that reads the whole file into memory before
    // its size is known here.
    final result = await FilePicker.pickFiles(withReadStream: true);
    final file = result?.files.firstOrNull;
    final stream = file?.readStream;
    if (file == null || stream == null) return null;
    if (file.size > FileTooLarge.limitBytes) throw const FileTooLarge();
    return PickedFile(name: file.name, bytes: await _read(stream));
  }

  /// All of [stream], stopping past the limit: the picker gives a size of 0
  /// for a file it could not measure.
  Future<Uint8List> _read(Stream<List<int>> stream) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      bytes.add(chunk);
      if (bytes.length > FileTooLarge.limitBytes) throw const FileTooLarge();
    }
    return bytes.takeBytes();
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
