import 'dart:math' as math;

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
) => _bars(
  layOutPlans(
    [for (final legs in plans) journeyBarsOf(_journey(legs))],
    room,
    _width,
  ),
);

List<List<PlacedBar>> _bars(List<PlacedRow> rows) => [
  for (final row in rows) row.bars,
];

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

  group('what a row shares with those above it', () {
    final bus = _leg('BUS', 0, 10, name: '100');
    final tram = _leg('TRAM', 20, 40, name: '4');
    final otherTram = _leg('TRAM', 30, 50, name: '5');

    List<String?> shared(
      List<Map<String, dynamic>> row,
      List<List<Map<String, dynamic>>> above,
    ) {
      final bars = journeyBarsOf(_journey(row));
      final keys = sharedWithAbove(bars, [
        for (final legs in above) journeyBarsOf(_journey(legs)),
      ]);
      return [
        for (final bar in bars)
          if (keys.contains(bar.key)) bar.leg.displayName,
      ];
    }

    test('is a ride right above, or past rows with nothing at its time', () {
      expect(
        shared(
          [bus, tram],
          [
            [bus],
          ],
        ),
        ['100'],
      );
      expect(
        shared(
          [bus, tram],
          [
            [bus],
            [otherTram],
            [otherTram],
          ],
        ),
        ['100'],
      );
    });

    test('is not a ride with another one between', () {
      expect(
        shared(
          [tram],
          [
            [tram],
            [otherTram],
          ],
        ),
        isEmpty,
      );
      expect(
        shared(
          [tram],
          [
            [otherTram],
            [tram],
          ],
        ),
        ['4'],
      );
    });

    test('looks past a ride that ends as this one starts, or a wait', () {
      final before = _leg('BUS', 10, 20, name: '200');
      final after = _leg('BUS', 40, 50, name: '200');
      expect(
        shared(
          [tram],
          [
            [tram],
            [before, after],
          ],
        ),
        ['4'],
      );
    });

    test('is nothing with no rows above, or empty ones', () {
      expect(shared([bus], []), isEmpty);
      expect(shared([bus], [[], []]), isEmpty);
      expect(
        shared([], [
          [bus],
        ]),
        isEmpty,
      );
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
        final placed = _bars(layOutPlans(rows, room, _width));
        final (s5, s5OnC) = (placed[0].first, placed[1].first);
        expect(s5OnC.bar.key, s5.bar.key);
        expect(s5OnC.left, s5.left);
        expect(s5OnC.right, s5.right);
        for (final row in placed) {
          _expectInside(row, room);
        }
      }
      expect(_names(layOutPlans(rows, 700, _width)[0].bars), [
        'S5',
        'ICE 597',
        '4',
      ]);
    });

    test('a marked change has room for its mark', () {
      final rows = [
        journeyBarsOf(
          _journey([
            _leg('BUS', 0, 10, name: '1'),
            _leg('HIGHSPEED_RAIL', 11, 200, name: 'ICE 597'),
          ]),
        ),
      ];
      final [off, on] = rows.single;
      double gap(Set<String> marked) {
        final row = layOutPlans(rows, 200, _width, marked: marked).single.bars;
        _expectInside(row, 200);
        return row.last.left - row.first.right;
      }

      expect(gap({on.key}), closeTo(kChangeMarkGap, 0.01));
      expect(gap({off.key}), lessThan(kChangeMarkGap - 1));
    });

    test('so has the way to the first ride, in front of the row', () {
      final rows = [
        journeyBarsOf(_journey([_leg('BUS', 10, 60, name: '1')])),
        journeyBarsOf(_journey([_leg('BUS', 10, 80, name: '2')])),
      ];
      final marked = {rows.first.single.key};
      final [first, second] = layOutPlans(rows, 200, _width, marked: marked);
      expect(first.bars.single.left, closeTo(kChangeMarkGap, 0.01));
      // On one axis, the other row starts there too.
      expect(second.bars.single.left, first.bars.single.left);
      _expectInside(second.bars, 200);

      final pinned = layOutPlans(
        rows,
        200,
        _width,
        marked: marked,
        pins: PinRoom(
          times: [
            for (final row in rows) (start: row.first.start - 1, end: null),
          ],
          width: 8,
          gap: 3,
          overhang: 0,
        ),
      ).first;
      final pin = pinned.startPin!;
      expect(pin, greaterThanOrEqualTo(4 - 0.01));
      expect(
        pinned.bars.single.left - pin,
        greaterThanOrEqualTo(kChangeMarkGap + 3 + 4 - 0.01),
      );
    });

    test('so has one that a late train leaves no time for', () {
      for (final late in [3, 6]) {
        final bars = journeyBarsOf(tripPlanALate(late));
        final row = layOutPlans(
          [bars],
          300,
          _width,
          marked: {bars[1].key},
        ).single.bars;
        expect(row[1].left - row[0].right, closeTo(kChangeMarkGap, 0.5));
      }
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
      expect(alone.single.bars.single.name, isNull);
      final both = layOutPlans(
        [
          [bars.single.unnamed],
          bars,
        ],
        300,
        _width,
      );
      expect(both[1].bars.single.name, 'ICE 597');
    });

    test('a train getting in after the next one left doesn\'t cover it', () {
      final rows = [
        for (final plan in [tripPlanALate(6), tripPlanB()]) journeyBarsOf(plan),
      ];
      for (final row in _bars(layOutPlans(rows, 260, _width))) {
        _expectInside(row, 260);
      }
    });
  });

  group('pins at the ends', () {
    const width = 14.0;
    const gap = 3.0;
    List<PlacedRow> place(
      List<List<Map<String, dynamic>>> plans,
      List<(int?, int?)> pins,
      double room, {
      double overhang = 0,
    }) => layOutPlans(
      [for (final legs in plans) journeyBarsOf(_journey(legs))],
      room,
      _width,
      pins: PinRoom(
        times: [
          for (final (start, end) in pins)
            (
              start: start == null
                  ? null
                  : minutesOf(_nine.add(Duration(minutes: start))),
              end: end == null
                  ? null
                  : minutesOf(_nine.add(Duration(minutes: end))),
            ),
        ],
        width: width,
        gap: gap,
        overhang: overhang,
      ),
    );

    test('stand at their time, the way on foot between', () {
      final row = place(
        [
          [_leg('BUS', 10, 20, name: '1')],
        ],
        [(0, 30)],
        400,
      ).single;
      final bus = row.bars.single;
      final scale = (row.endPin! - row.startPin!) / 30;
      expect(bus.left - row.startPin!, closeTo(10 * scale, kBarGap));
      expect(row.endPin! - bus.right, closeTo(10 * scale, kBarGap));
      // The first and last things there are.
      expect(row.startPin, closeTo(width / 2, 0.01));
      expect(row.endPin, closeTo(400 - width / 2, 0.01));
    });

    test('keep clear of the bars where there is no time for them', () {
      for (final room in [30.0, 200.0]) {
        final row = place(
          [
            [_leg('BUS', 0, 600, name: '1')],
          ],
          [(0, 600)],
          room,
        ).single;
        final bus = row.bars.single;
        expect(bus.left - row.startPin!, closeTo(width / 2 + gap, 0.01));
        expect(row.endPin! - bus.right, closeTo(width / 2 + gap, 0.01));
      }
    });

    test('of one moment stand under each other', () {
      final rows = place(
        [
          [_leg('BUS', 0, 30, name: '1')],
          [_leg('TRAM', 2, 28, name: '4')],
        ],
        [(0, 30), (0, 30)],
        300,
      );
      expect(rows[1].startPin, rows[0].startPin);
      expect(rows[1].endPin, rows[0].endPin);
      expect(rows[0].startPin, lessThan(rows[0].bars.first.left));
    });

    test('may stand out as far as they are told, and only where asked', () {
      final row = place(
        [
          [_leg('BUS', 0, 60, name: '1')],
        ],
        [(null, 60)],
        200,
        overhang: 6,
      ).single;
      expect(row.startPin, isNull);
      expect(row.bars.first.left, closeTo(0, 0.01));
      expect(row.endPin! + width / 2, closeTo(206, 0.01));
    });

    test('none on a plan without legs', () {
      final rows = place(
        [
          [_leg('BUS', 0, 60, name: '1')],
          [],
        ],
        [(0, 60), (0, 60)],
        200,
      );
      expect(rows[1].startPin, isNull);
      expect(rows[1].endPin, isNull);
    });
  });

  group('what plans share', () {
    List<Leg> legs(List<Map<String, dynamic>> legs) => _journey(legs).legs;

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

  group('a strip', () {
    /// [count] rides of ten minutes, a minute apart.
    List<Map<String, dynamic>> rides(int count) => [
      for (var i = 0; i < count; i++)
        _leg('BUS', i * 11, i * 11 + 10, name: 'B$i'),
    ];
    List<List<JourneyBar>> rowOf(List<Map<String, dynamic>> legs) => [
      journeyBarsOf(_journey(legs)),
    ];
    List<PlacedBar> strip(List<Map<String, dynamic>> legs, double room) =>
        layOutToScale(
          withWalksThatFit(rowOf(legs), room, _width),
          room,
          _width,
        ).single.bars;

    test('has room for its shape with an eighth to spare past the icons', () {
      // Four icons and the gaps between them take 97.
      expect(showsShapeIn(rowOf(rides(4)), 97 / 0.875, _width), isTrue);
      expect(showsShapeIn(rowOf(rides(4)), 97, _width), isFalse);
      expect(showsShapeIn(rowOf(rides(5)), 97 / 0.875, _width), isFalse);
      expect(showsShapeIn(rowOf(rides(1)), 22 / 0.875, _width), isTrue);
      expect(showsShapeIn(rowOf(const []), 0, _width), isTrue);
    });

    test('needs more of it for a mark', () {
      final rows = rowOf(rides(4));
      final marked = {rows.single[2].key};
      expect(showsShapeIn(rows, 112, _width), isTrue);
      expect(showsShapeIn(rows, 112, _width, marked: marked), isFalse);
      expect(showsShapeIn(rows, 130, _width, marked: marked), isTrue);
    });

    test('a walk goes before a ride, the shortest first', () {
      final legs = [
        _leg('BUS', 0, 10, name: 'A'),
        _leg('WALK', 10, 18, end: 'P'),
        _leg('BUS', 20, 30, name: 'B'),
        _leg('WALK', 30, 36, end: 'Q'),
        _leg('BUS', 40, 50, name: 'C'),
      ];
      List<double> walksIn(double room) => [
        for (final placed in strip(legs, room))
          if (placed.bar.isWalk) placed.bar.minutes,
      ];
      expect(walksIn(200), [8, 6]);
      expect(walksIn(120), [8]);
      expect(walksIn(90), isEmpty);
      expect(strip(legs, 90).map((placed) => placed.bar.leg.displayName), [
        'A',
        'B',
        'C',
      ]);
    });

    test('a walk goes before a name does', () {
      final legs = [
        _leg('HIGHSPEED_RAIL', 0, 60, name: 'ICE 597'),
        _leg('WALK', 60, 70),
        _leg('HIGHSPEED_RAIL', 75, 135, name: 'ICE 91'),
      ];
      expect(
        strip(legs, 100).where((placed) => placed.bar.isWalk),
        hasLength(1),
      );
      expect(_names(strip(legs, 100)), everyElement(isNull));
    });

    test('a walk all the way stays', () {
      expect(strip([_leg('WALK', 0, 30)], 10), hasLength(1));
    });

    test('one ride has all of it, and its name', () {
      final bar = strip([
        _leg('HIGHSPEED_RAIL', 0, 75, name: 'ICE 597'),
      ], 328).single;
      expect((bar.left, bar.name), (0, 'ICE 597'));
      expect(bar.width, closeTo(328, 0.1));
    });

    test('a short ride does without a name that would make it look long', () {
      final legs = [
        _leg('SUBURBAN', 0, 6, name: 'S41 Ring'),
        _leg('NIGHT_RAIL', 20, 650, name: 'NJ 409'),
      ];
      for (final room in [120.0, 200.0, 328.0]) {
        final [short, long] = strip(legs, room);
        expect(short.name, isNull);
        expect(long.width, greaterThan(2 * short.width));
      }
    });

    test('a name is there where the ride is long enough for it', () {
      final legs = [
        _leg('BUS', 0, 5, name: '100'),
        _leg('HIGHSPEED_RAIL', 10, 100, name: 'ICE 597'),
        _leg('BUS', 105, 110, name: 'M41'),
      ];
      expect(_names(strip(legs, 260)), [null, 'ICE 597', null]);
    });

    test('however many rides, none is lost and none lies on another', () {
      for (final count in [1, 10, 13, 14, 40]) {
        final bars = strip(rides(count), 328);
        expect(bars, hasLength(count));
        _expectInside(bars, 328);
        final least = [for (final bar in bars) bar.width].reduce(math.min);
        // Thirteen icons fit with their gaps, and no more.
        expect(least >= 22 - 0.01, count <= 13, reason: '$count rides');
      }
    });

    test('a thin line under it asks for no icon', () {
      final [own] = rowOf(rides(2));
      final [other] = rowOf([
        for (var i = 0; i < 5; i++) _leg('BUS', 2 * i, 2 * i + 1, name: 'T$i'),
      ]);
      PlacedBar first(List<JourneyBar> row) =>
          layOutToScale([own, row], 200, _width).first.bars.first;
      expect(
        first([for (final bar in other) bar.thin]).width,
        lessThan(first([for (final bar in other) bar.unnamed]).width),
      );
    });
  });
}
