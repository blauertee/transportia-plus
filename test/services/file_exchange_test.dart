import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/services/file_exchange.dart';
import 'package:transportia/utils/file_too_large.dart';

const _pickerChannel = MethodChannel('miguelruivo.flutter.plugins.filepicker');

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late Directory folder;
  late List<MethodCall> calls;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('file_exchange_test');
    calls = [];
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(_pickerChannel, null);
    folder.deleteSync(recursive: true);
  });

  /// What the system's picker answers: a file at [path] said to be [size]
  /// bytes, or null for backing out.
  void answer(({String path, int size})? file) {
    messenger.setMockMethodCallHandler(_pickerChannel, (call) async {
      calls.add(call);
      if (file == null) return null;
      return [
        {'name': 'berlin.kml', 'path': file.path, 'size': file.size},
      ];
    });
  }

  File fileOf(int bytes) {
    final file = File('${folder.path}/berlin.kml');
    file.openSync(mode: FileMode.write)
      ..truncateSync(bytes)
      ..closeSync();
    return file;
  }

  test('a picked file comes with its name and what it holds', () async {
    final file = File('${folder.path}/berlin.kml')..writeAsStringSync('<kml/>');
    answer((path: file.path, size: file.lengthSync()));

    final picked = await const FileExchange().pick();

    expect(picked!.name, 'berlin.kml');
    expect(String.fromCharCodes(picked.bytes), '<kml/>');
  });

  test('the picker is never asked to load the file itself', () async {
    answer(null);

    expect(await const FileExchange().pick(), isNull);
    expect((calls.single.arguments as Map)['withData'], isFalse);
  });

  test('a file past the limit is refused without being read', () async {
    // No such file: reading it would fail in another way.
    answer((
      path: '${folder.path}/video.mp4',
      size: FileTooLarge.limitBytes + 1,
    ));

    await expectLater(
      const FileExchange().pick(),
      throwsA(isA<FileTooLarge>()),
    );
  });

  test('a file at the limit exactly is read', () async {
    final file = fileOf(FileTooLarge.limitBytes);
    answer((path: file.path, size: FileTooLarge.limitBytes));

    final picked = await const FileExchange().pick();

    expect(picked!.bytes, hasLength(FileTooLarge.limitBytes));
  });

  test('a file of unknown size is refused once it passes the limit', () async {
    final file = fileOf(FileTooLarge.limitBytes + 1);
    answer((path: file.path, size: 0));

    await expectLater(
      const FileExchange().pick(),
      throwsA(isA<FileTooLarge>()),
    );
  });
}
