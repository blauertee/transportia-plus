import 'dart:io';

import 'package:flutter/services.dart';

const String _kMaterialFonts = 'bin/cache/artifacts/material_fonts';

const List<String> _kRoboto = [
  'Roboto-Regular.ttf',
  'Roboto-Medium.ttf',
  'Roboto-Bold.ttf',
  'Roboto-Black.ttf',
];

/// The family the test font stands in for, so text without one of its own is
/// drawn in what is loaded here too.
const List<String> _kFamilies = ['Roboto', 'FlutterTest'];

/// Draws text in Roboto, from the SDK. The test font's glyphs are squares
/// about twice as wide as real ones, so a test asking whether text fits
/// needs this. Call from `setUpAll`.
Future<void> loadRealFonts() async {
  final fonts = _materialFonts();
  for (final family in _kFamilies) {
    final loader = FontLoader(family);
    for (final file in _kRoboto) {
      loader.addFont(
        File('${fonts.path}/$file').readAsBytes().then(ByteData.sublistView),
      );
    }
    await loader.load();
  }
}

Directory _materialFonts() {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null) return Directory('$root/$_kMaterialFonts');
  var dir = File(Platform.resolvedExecutable).parent;
  while (dir.parent.path != dir.path) {
    final candidate = Directory('${dir.path}/$_kMaterialFonts');
    if (candidate.existsSync()) return candidate;
    dir = dir.parent;
  }
  throw StateError('Cannot find the SDK fonts; set FLUTTER_ROOT to the SDK.');
}
