import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/utils/journey_bars.dart';

import '../support/trip_plans_fixture.dart';

/// 22 for the icon alone, and 8 more for each letter of a name after it.
double _width(String? name) => name == null ? 22 : 25 + 8.0 * name.length;

final DateTime _nine = DateTime.utc(2026, 5, 2, 9);

/// A leg from [from] to [to], minutes past nine; a ride when it has a
/// [name], the same one wherever name and times are.
Map<String, dynamic> _leg(
  String mode,
  int from,
  int to, {
  String? name,
  String start = 'X',
  String end = 'Y',
}) {
  String at(int minutes) =>
      _nine.add(Duration(minutes: minutes)).toIso8601String();
  Map<String, dynamic> place(String name) => {
    'name': name,
    'stopId': name,
    'lat': 52.5,
    'lon': 13.4,
    'level': 0,
  };
  return {
    'mode': mode,
    'from': place(start),
    'to': place(end),
    'startTime': at(from),
    'endTime': at(to),
    'scheduledStartTime': at(from),
    'scheduledEndTime': at(to),
    'duration': (to - from) * 60,
    if (name != null) ...{'tripId': '$name at $from', 'displayName': name},
  };
}

Itinerary _journey(List<Map<String, dynamic>> legs) => Itinerary.fromJson({
  'duration': 0,
  'startTime': legs.isEmpty ? _nine.toIso8601String() : legs.first['startTime'],
  'endTime': legs.isEmpty ? _nine.toIso8601String() : legs.last['endTime'],
  'transfers': 0,
  'legs': legs,
});

List<PlacedBar> _own(List<Map<String, dynamic>> legs, double room) =>
    layOutJourney(journeyBarsOf(_journey(legs)), room, _width);

List<List<PlacedBar>> _plans(
  List<List<Map<String, dynamic>>> plans,
  double room,
) => layOutPlans(
  [for (final legs in plans) journeyBarsOf(_journey(legs))],
  room,
  _width,
);

List<String?> _names(List<PlacedBar> row) => [for (final p in row) p.name];

/// Nothing over the edges, and nothing over its neighbour.
void _expectInside(List<PlacedBar> row, double room) {
  var from = 0.0;
  for (final placed in row) {
    expect(placed.left, greaterThanOrEqualTo(from - 0.01));
    expect(placed.width, greaterThanOrEqualTo(0));
    from = placed.right;
  }
  expect(from, lessThanOrEqualTo(room + 0.01));
}

void main() {
  group('what a bar can say', () {
    List<String> names(String mode, String name) =>
        barNamesOf(_journey([_leg(mode, 0, 9, name: name)]).legs.single);

    test('a train\'s number after its whole name', () {
      expect(names('HIGHSPEED_RAIL', 'ICE 597'), ['ICE 597', '597']);
      expect(names('HIGHSPEED_RAIL', 'ICE 91'), ['ICE 91', '91']);
      expect(names('REGIONAL_RAIL', 'RE 59455'), ['RE 59455', '59455']);
    });

    test('not a number that would say nothing alone', () {
      expect(names('REGIONAL_RAIL', 'RE 3'), ['RE 3']);
      expect(names('REGIONAL_RAIL', 'RB 22'), ['RB 22']);
      expect(names('HIGHSPEED_RAIL', 'ICE 1'), ['ICE 1']);
      expect(names('SUBURBAN', 'S5'), ['S5']);
      expect(names('BUS', 'Bus Express'), ['Bus Express']);
    });

    test('without the train number in brackets, unless it is all there is', () {
      expect(names('REGIONAL_RAIL', 'RB15 (84284)'), ['RB15']);
      expect(names('REGIONAL_RAIL', '(59455)'), ['59455']);
    });

    test('nothing for a ride its feed doesn\'t name', () {
      expect(names('BUS', ' '), isEmpty);
    });
  });

  group('which legs get a bar', () {
    test('rides, and walks longer than five minutes', () {
      final bars = journeyBarsOf(
        _journey([
          _leg('WALK', 0, 5),
          _leg('BUS', 5, 6, name: '100'),
          _leg('WALK', 6, 12),
          _leg('TRAM', 12, 20, name: 'M4'),
        ]),
      );
      expect([for (final bar in bars) bar.leg.mode], ['BUS', 'WALK', 'TRAM']);
    });

    test('a bike however short, since it has to be brought', () {
      final bars = journeyBarsOf(
        _journey([_leg('BIKE', 0, 3), _leg('BUS', 5, 20, name: '100')]),
      );
      expect(bars, hasLength(2));
    });

    test('a walk that is the whole journey, over the whole width', () {
      final row = _own([_leg('WALK', 0, 4)], 300);
      expect(row.single.width, closeTo(300, 0.01));
    });

    test('none for a journey without legs', () {
      expect(_own([], 300), isEmpty);
      expect(_plans([[], []], 300), [isEmpty, isEmpty]);
      expect(_plans([], 300), isEmpty);
    });
  });

  group('one journey', () {
    test('fills the width, longer rides wider', () {
      final row = _own([
        _leg('BUS', 0, 10, name: '100'),
        _leg('REGIONAL_RAIL', 15, 75, name: 'RE1'),
        _leg('TRAM', 80, 100, name: '4'),
      ], 360);
      expect(row.first.left, 0);
      expect(row.last.right, closeTo(360, 0.01));
      expect(row[1].width, greaterThan(row[2].width));
      expect(row[2].width, greaterThan(row[0].width));
      expect(_names(row), ['100', 'RE1', '4']);
      _expectInside(row, 360);
    });

    test('a walk between rides stays a square', () {
      final row = _own([
        _leg('BUS', 0, 10, name: '100'),
        _leg('WALK', 10, 50),
        _leg('TRAM', 50, 60, name: '4'),
      ], 360);
      expect(row[1].width, closeTo(22, 0.01));
      expect(row[1].name, isNull);
    });

    test('short of room, the ride ranked higher keeps its name', () {
      final legs = [
        _leg('BUS', 0, 60, name: '100'),
        _leg('HIGHSPEED_RAIL', 65, 75, name: 'ICE 597'),
      ];
      // Room for the number, then for the whole name, then for the bus's.
      expect(_names(_own(legs, 22 + 3 + 49)), [null, '597']);
      expect(_names(_own(legs, 22 + 3 + 81)), ['100', '597']);
      expect(_names(_own(legs, 49 + 3 + 81)), ['100', 'ICE 597']);
    });

    test('of two alike, the longer', () {
      final row = _own([
        _leg('BUS', 0, 5, name: '100'),
        _leg('BUS', 5, 50, name: '200'),
      ], 22 + 3 + 49);
      expect(_names(row), [null, '200']);
    });

    test('short walks give way before a long-distance train loses its name, '
        'and not for a bus', () {
      List<Map<String, dynamic>> legs(String mode, String name) => [
        _leg('WALK', 0, 6),
        _leg(mode, 6, 60, name: name),
        _leg('WALK', 60, 80),
      ];
      const room = 22 + 3 + 49.0;
      final train = _own(legs('HIGHSPEED_RAIL', 'ICE 597'), room);
      expect(
        [for (final p in train) p.bar.leg.mode],
        ['HIGHSPEED_RAIL', 'WALK'],
      );
      expect(train.first.name, '597');

      final bus = _own(legs('BUS', '597'), room);
      expect(bus, hasLength(3));
      expect(_names(bus), everyElement(isNull));
    });

    test('more rides than squares fit all come down alike', () {
      final legs = [
        for (var i = 0; i < 12; i++)
          _leg('BUS', i * 10, i * 10 + 9, name: '$i'),
      ];
      final row = _own(legs, 120);
      _expectInside(row, 120);
      expect({for (final p in row) p.width.toStringAsFixed(3)}, hasLength(1));
      for (final room in [0.0, -20.0, 5.0]) {
        // Less room than the gaps between them take.
        expect([for (final p in _own(legs, room)) p.width], everyElement(0));
      }
    });

    test('rides the feed gives no time still have a bar', () {
      final row = _own([
        _leg('BUS', 0, 0, name: '1'),
        _leg('BUS', 0, 0, name: '2'),
        _leg('BUS', 0, 30, name: '3'),
      ], 300);
      expect(_names(row), ['1', '2', '3']);
      _expectInside(row, 300);
    });
  });

  group('several plans', () {
    test('the same moment is at the same place in every row', () {
      final rows = _plans([
        [
          _leg('BUS', 0, 20, name: '100'),
          _leg('HIGHSPEED_RAIL', 30, 90, name: 'ICE 597'),
        ],
        [
          _leg('TRAM', 10, 25, name: '4'),
          _leg('HIGHSPEED_RAIL', 30, 90, name: 'ICE 597'),
        ],
        [_leg('REGIONAL_RAIL', 20, 90, name: 'RE1')],
      ], 300);
      expect(rows[1].last.left, rows[0].last.left);
      expect(rows[1].last.right, rows[0].last.right);
      expect(rows[2].last.right, rows[0].last.right);
      expect(rows[1].first.left, greaterThan(rows[0].first.left));
      // RE1 leaves as the 100 gets in.
      expect(rows[2].first.left, closeTo(rows[0].first.right + kBarGap, 0.01));
      for (final row in rows) {
        _expectInside(row, 300);
      }
    });

    test('real plans line up, at any width', () {
      final rows = [
        for (final plan in [tripPlanA(), tripPlanC(), tripPlanB()])
          journeyBarsOf(plan),
      ];
      for (final room in [90.0, 200.0, 500.0]) {
        final placed = layOutPlans(rows, room, _width);
        final (s5, s5OnC) = (placed[0].first, placed[1].first);
        expect(s5OnC.bar.key, s5.bar.key);
        expect(s5OnC.left, s5.left);
        expect(s5OnC.right, s5.right);
        for (final row in placed) {
          _expectInside(row, room);
        }
      }
      expect(_names(layOutPlans(rows, 700, _width)[0]), ['S5', 'ICE 597', '4']);
    });

    test('a change drawn as a strip has room to be seen', () {
      final rows = [
        journeyBarsOf(
          _journey([
            _leg('BUS', 0, 10, name: '1'),
            _leg('HIGHSPEED_RAIL', 11, 200, name: 'ICE 597'),
          ]),
        ),
      ];
      final [off, on] = rows.single;
      double gap(Set<String> changes) {
        final row = layOutPlans(rows, 200, _width, changes: changes).single;
        _expectInside(row, 200);
        return row.last.left - row.first.right;
      }

      expect(gap({changeKey(off.key, on.key)}), closeTo(kChangeStripGap, 0.01));
      expect(gap({changeKey(on.key, off.key)}), lessThan(kChangeStripGap - 1));
    });

    test('a walk stands in the middle of its time', () {
      final row = _plans([
        [
          _leg('BUS', 0, 10, name: '1'),
          _leg('WALK', 10, 70),
          _leg('BUS', 70, 80, name: '2'),
        ],
      ], 400).single;
      expect(row[1].width, 22);
      expect(
        row[1].left - row[0].right,
        closeTo(row[2].left - row[1].right, 0.01),
      );
    });

    test('an unnamed ride asks for no room, and the same one named does', () {
      final bars = journeyBarsOf(
        _journey([_leg('HIGHSPEED_RAIL', 0, 60, name: 'ICE 597')]),
      );
      final alone = layOutPlans(
        [
          [bars.single.unnamed],
        ],
        300,
        _width,
      );
      expect(alone.single.single.name, isNull);
      final both = layOutPlans(
        [
          [bars.single.unnamed],
          bars,
        ],
        300,
        _width,
      );
      expect(both[1].single.name, 'ICE 597');
    });

    test('a train getting in after the next one left doesn\'t cover it', () {
      final rows = [
        for (final plan in [tripPlanALate(6), tripPlanB()]) journeyBarsOf(plan),
      ];
      for (final row in layOutPlans(rows, 260, _width)) {
        _expectInside(row, 260);
      }
    });
  });

  group('what plans share', () {
    List<Leg> legs(List<Map<String, dynamic>> legs) => _journey(legs).legs;

    test('a change on foot between the same two rides, however short', () {
      final bus = _leg('BUS', 0, 10, name: '1', end: 'P');
      final tram = _leg('TRAM', 15, 30, name: '4', start: 'P');
      final walk = _leg('WALK', 10, 12, start: 'P', end: 'P');
      final keys = legKeys(legs([bus, tram]));
      final change = changeKey(keys.first, keys.last);
      expect(journeyKeys(legs([bus, walk, tram])), contains(change));
      // Staying seated, or a change with no walk in it, is no way on foot.
      expect(journeyKeys(legs([bus, tram])), isNot(contains(change)));
      expect(journeyKeys(const []), isEmpty);
    });

    test('a walk to the same place from the same ride', () {
      final bus = _leg('BUS', 0, 10, name: '1', end: 'P');
      String lastKey(Map<String, dynamic> ride, Map<String, dynamic> walk) =>
          legKeys(legs([ride, walk])).last;
      final walk = _leg('WALK', 10, 18, start: 'P', end: 'Home');
      final key = lastKey(bus, walk);
      expect(lastKey(bus, walk), key);
      expect(
        lastKey(bus, _leg('WALK', 10, 18, start: 'P', end: 'Work')),
        isNot(key),
      );
      expect(
        lastKey(_leg('BUS', 2, 10, name: '2', end: 'P'), walk),
        isNot(key),
      );
    });
  });
}
