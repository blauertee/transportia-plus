import 'dart:io';
import 'dart:typed_data';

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

  static File get _exchanged =>
      File('${Directory.systemTemp.path}/exchanged.json');

  /// The file the rider picks, or null when they back out.
  ///
  /// Any type is offered: Android knows few of these formats by their
  /// MIME type, so filtering on it would hide the very files asked for.
  /// Throws [FileTooLarge] past [FileTooLarge.limitBytes].
  Future<PickedFile?> pick() async {
    // TEMPORARY, never to merge: the file [share] wrote, not the picker's.
    final file = _exchanged;
    if (!file.existsSync()) return null;
    if (file.lengthSync() > FileTooLarge.limitBytes) throw const FileTooLarge();
    final stream = file.openRead();
    return PickedFile(name: 'exchanged.json', bytes: await _read(stream));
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
    await _exchanged.writeAsBytes(bytes, flush: true);
  }
}
