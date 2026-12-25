import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The only files that may name a glyph; everything else names a meaning.
const Set<String> _kGlyphFiles = {
  'lib/theme/ui_icons.dart',
  // How each transport mode looks.
  'lib/constants/mode_looks.dart',
  // Our own glyphs, and the ones riders pick and save by name.
  'lib/utils/transportia_icons.dart',
  'lib/utils/app_icons.dart',
  'lib/utils/icon_catalogue.dart',
  'lib/utils/icon_catalogue.g.dart',
};

final _glyph = RegExp(r'\b(LucideIcons\d*|TransportiaIcons)\.|\bIconData\(');

void main() {
  test('icons come from UiIcons', () {
    final offences = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      if (_kGlyphFiles.contains(file.path)) continue;
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final code = lines[i].replaceFirst(RegExp(r'//.*$'), '');
        if (_glyph.hasMatch(code)) offences.add('${file.path}:${i + 1}');
      }
    }
    expect(
      offences,
      isEmpty,
      reason: 'read the rules on UiIcons (lib/theme/ui_icons.dart)',
    );
  });

  test('every icon of UiIcons is used', () {
    const home = 'lib/theme/ui_icons.dart';
    final names = RegExp(
      r'static const IconData (\w+)',
    ).allMatches(File(home).readAsStringSync()).map((match) => match[1]!);
    final code = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart') && file.path != home)
          file.readAsStringSync(),
    ].join('\n');
    expect(names, isNotEmpty);
    expect([
      for (final name in names)
        if (!RegExp('UiIcons\\.$name\\b').hasMatch(code)) name,
    ], isEmpty);
  });
}
