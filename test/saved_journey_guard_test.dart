import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Where journeys are shown, and so where they are looked up.
const List<String> _kDirs = ['lib/screens/', 'lib/widgets/'];

/// Ways of asking by hand whether a journey is saved, or as which plan:
/// each misses the journeys saved as a part of one.
const List<String> _kByHand = [
  // saved.where((t) => t.id == id), any, firstWhere... Not a trip's groups,
  // which are called g or group: those have only their own id.
  r'\((?!g\)|group\))(\w+)\)\s*=>\s*\1\.id\s*==',
  // {for (final trip in saved) trip.id: ...}, or a set of the ids.
  r'\bfor\s*\(final \w+ in (?:\w+\.)*(?:saved\w*|value)\)\s*\w+\.id\b',
  r'\.(?:covers|isWholly)\(',
  r'\bSavedTripsService\.isSaved\(',
];

/// Comparing ids where it is no such question, by file.
const Map<String, List<String>> _kAllowed = {
  // Reading back the trip just stored, by the id it was stored under.
  'lib/widgets/join_trip_flow.dart': ['(t) => t.id == joined.id'],
  'lib/widgets/replace_trip.dart': ['(t) => t.id == journey.id'],
  'lib/widgets/save_trip_flow.dart': [
    '(t) => t.id == backupFor.id',
    '(t) => t.id == trip.id',
  ],
  // Whether the plan to change is still in its trip.
  'lib/widgets/plan_actions_sheet.dart': ['(it) => it.id == plan.id'],
  // Which of a trip's plans is on screen.
  'lib/screens/itinerary_detail_screen.dart': ['(plan) => plan.id == openId'],
};

/// [source] with its comments blanked out.
String _code(String source) => source
    .split('\n')
    .map((line) => line.replaceFirst(RegExp(r'//.*$'), ''))
    .join('\n');

/// Where [source] looks saved trips up by hand, but for [allowed]: the line
/// and what is there.
List<(int, String)> _byHand(String source, {List<String> allowed = const []}) {
  var code = _code(source);
  for (final snippet in allowed) {
    code = code.replaceAll(snippet, '');
  }
  return [
    for (final rule in _kByHand)
      for (final match in RegExp(rule).allMatches(code))
        (
          '\n'.allMatches(code.substring(0, match.start)).length + 1,
          match.group(0)!,
        ),
  ];
}

void main() {
  test('screens and widgets look up saved journeys only through '
      'SavedJourney', () {
    final offences = <String>[];
    for (final dir in _kDirs) {
      final files = Directory(dir)
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.dart'));
      for (final file in files) {
        final source = file.readAsStringSync();
        // Other things have ids too: favourites, stops, calendars.
        if (!source.contains('models/saved_trip.dart')) continue;
        for (final (line, what) in _byHand(
          source,
          allowed: _kAllowed[file.path] ?? const [],
        )) {
          offences.add(
            '${file.path}:$line: "$what": ask SavedJourney.find '
            '(lib/models/saved_journey.dart)',
          );
        }
      }
    }
    expect(offences, isEmpty, reason: offences.join('\n'));
  });

  test('what is allowed is still there', () {
    for (final MapEntry(key: path, value: snippets) in _kAllowed.entries) {
      final code = _code(File(path).readAsStringSync());
      for (final snippet in snippets) {
        expect(code, contains(snippet), reason: path);
      }
    }
  });

  test('it finds the ways it is there for', () {
    for (final code in [
      'final stored = saved.where((t) => t.id == _savedId).firstOrNull;',
      'if (saved.any((trip) =>\n    trip.id == id)) return;',
      'final byId = {for (final trip in saved) trip.id: trip};',
      'groups.any((g) => g.plans.any((p) => p.id == backupFor.id))',
      'saved.where((t) => t.covers(id))',
    ]) {
      expect(_byHand(code), hasLength(1), reason: code);
    }
    for (final code in [
      'groups.any((g) => g.id == into)',
      'for (final plan in plans) if (plan.id != trip.plan.id) plan',
      '// saved.where((t) => t.id == id)',
    ]) {
      expect(_byHand(code), isEmpty, reason: code);
    }
  });
}
