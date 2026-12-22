import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/backup.dart';

Uint8List _json(Object value) => utf8.encode(jsonEncode(value));

void main() {
  final backup = Backup(
    storageVersion: '1.0.6',
    madeAt: DateTime.utc(2026, 12, 14, 8),
    values: {
      'app_theme': 'dark',
      'vibrations_enabled': false,
      'place_bias': 2,
      'last_walk_speed': 2.0,
      'some_list': ['a', 'b'],
      'favorite_places': jsonEncode([{}, {}, {}]),
      'saved_trips': jsonEncode([{}]),
      'recent_trips': jsonEncode([{}, {}]),
      'saved_places_search': jsonEncode([{}]),
      'saved_places_timetable': '[]',
    },
  );

  test('comes back as it went, each value its own type', () {
    final back = Backup.decode(backup.encode());

    expect(back.storageVersion, '1.0.6');
    expect(back.madeAt, DateTime.utc(2026, 12, 14, 8));
    expect(back.values, backup.values);
    // JSON alone would read 2.0 back as the int 2.
    expect(back.values['last_walk_speed'], isA<double>());
    expect(back.values['place_bias'], isA<int>());
    expect(back.values['some_list'], isA<List<String>>());
  });

  test('counts places, trips and recent ones the same for any backup', () {
    final summary = backup.summary;
    expect(summary.savedPlaces, 3);
    expect(summary.savedTrips, 1);
    // Recent trips with the places recently searched for.
    expect(summary.recentTrips, 3);
    expect(summary.appVersion, '1.0.6');
    expect(summary.madeAt, DateTime.utc(2026, 12, 14, 8));
  });

  group('counts saved trips as the Saved tab lists them', () {
    int savedTrips(List<Map<String, Object>> stored) => Backup(
      storageVersion: '1.0.6',
      madeAt: DateTime.utc(2026),
      values: {'saved_trips': jsonEncode(stored)},
    ).summary.savedTrips;

    test('a trip with two plans once', () {
      expect(
        savedTrips([
          {'id': 'a', 'group': 'a', 'letter': 'A'},
          {'id': 'b', 'group': 'a', 'letter': 'B'},
        ]),
        1,
      );
    });

    test('trips apart, their plans mixed in the list', () {
      expect(
        savedTrips([
          {'id': 'a', 'group': 'a', 'letter': 'A'},
          {'id': 'c', 'group': 'c', 'letter': 'A'},
          {'id': 'b', 'group': 'a', 'letter': 'B'},
          {'id': 'd', 'group': 'c', 'letter': 'B'},
          {'id': 'e', 'group': 'e'},
        ]),
        3,
      );
    });

    test('each on its own in a backup from before trips had plans', () {
      expect(
        savedTrips([
          {'id': 'a'},
          {'id': 'b'},
        ]),
        2,
      );
    });

    test('none when there are none', () => expect(savedTrips([]), 0));
  });

  test('a list it cannot read counts as none', () {
    final odd = Backup(
      storageVersion: '1.0.6',
      madeAt: DateTime.utc(2026),
      values: {'favorite_places': 'not json', 'saved_trips': '{}'},
    );
    expect(odd.summary.savedPlaces, 0);
    expect(odd.summary.savedTrips, 0);
    expect(odd.summary.recentTrips, 0);
  });

  group('refuses what is not a backup it can read', () {
    final good = {
      'kind': 'transportia-backup',
      'format': 1,
      'storageVersion': '1.0.6',
      'madeAt': '2026-12-14T08:00:00.000Z',
      'values': <String, Object>{},
    };
    final cases = <String, Uint8List>{
      'nothing': Uint8List(0),
      'not JSON': utf8.encode('<kml/>'),
      'a JSON list': _json([1, 2]),
      'another app\'s JSON': _json({'name': 'Alexanderplatz'}),
      'a later format': _json({...good, 'format': 2}),
      'no version': _json({...good}..remove('storageVersion')),
      'no date': _json({...good, 'madeAt': 'yesterday'}),
      'no values': _json({...good}..remove('values')),
      'a value without its type': _json({
        ...good,
        'values': {'app_theme': 'dark'},
      }),
      'a value not of its type': _json({
        ...good,
        'values': {
          'place_bias': {'type': 'int', 'value': 'two'},
        },
      }),
      'a list of more than text': _json({
        ...good,
        'values': {
          'some_list': {
            'type': 'stringList',
            'value': ['a', 1],
          },
        },
      }),
    };
    for (final MapEntry(key: name, value: bytes) in cases.entries) {
      test(name, () {
        expect(() => Backup.decode(bytes), throwsA(isA<BackupUnreadable>()));
      });
    }

    test('but reads the good one', () {
      expect(Backup.decode(_json(good)).values, isEmpty);
    });
  });
}
