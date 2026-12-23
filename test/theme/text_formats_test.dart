import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Where sizes and weights are defined, and so the one place that may write
/// them.
const String _kTheme = 'lib/theme/';

/// A size or weight handed to a style or a widget. Reading one back
/// (`style.fontSize!`) is fine.
final RegExp _written = RegExp(r'\b(fontSize|fontWeight)\s*:');

/// [source] without its line comments, which may well talk about a size.
String _code(String source) => source.replaceAll(RegExp('//.*'), '');

List<String> _writtenIn(String source) => [
  for (final (i, line) in _code(source).split('\n').indexed)
    if (_written.hasMatch(line)) '${i + 1}: ${line.trim()}',
];

void main() {
  test('finds a size or weight written into a style or a widget', () {
    expect(
      _writtenIn('''
Text('a', style: TextStyle(fontSize: 13));
Badge(fontWeight : FontWeight.w600);
'''),
      hasLength(2),
    );
  });

  test('leaves comments, and sizes read back, alone', () {
    expect(
      _writtenIn('''
// TextStyle(fontSize: 13) would be a format of its own
final size = TextFormats.body.fontSize!;
'''),
      isEmpty,
    );
  });

  test('every text outside the theme is drawn in one of its formats', () {
    final written = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            !file.path.startsWith(_kTheme))
          for (final line in _writtenIn(file.readAsStringSync()))
            '${file.path}:$line',
    ];

    expect(
      written,
      isEmpty,
      reason:
          'Use a format from lib/theme/text_formats.dart (or a role from '
          'app_text.dart) instead of a size or weight of its own:\n'
          '${written.join('\n')}',
    );
  });
}
