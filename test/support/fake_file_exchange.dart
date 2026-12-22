import 'dart:typed_data';

import 'package:transportia/services/app_restart.dart';
import 'package:transportia/services/file_exchange.dart';

/// A file handed to the share sheet.
typedef SharedFile = ({Uint8List bytes, String fileName, String mimeType});

/// The file picker and share sheet, scripted: [next] is what the rider
/// picks, [error] what picking throws instead.
class FakeFileExchange extends FileExchange {
  FakeFileExchange();

  PickedFile? next;
  Object? error;
  int picks = 0;
  final List<SharedFile> shared = [];

  @override
  Future<PickedFile?> pick() async {
    picks++;
    if (error case final error?) throw error;
    return next;
  }

  @override
  Future<void> share({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
  }) async {
    shared.add((bytes: bytes, fileName: fileName, mimeType: mimeType));
  }
}

/// A restart that counts instead, and says whether the platform could.
class FakeAppRestart extends AppRestart {
  FakeAppRestart({this.canRestart = true});

  final bool canRestart;
  int restarts = 0;

  @override
  Future<bool> restart() async {
    restarts++;
    return canRestart;
  }
}
