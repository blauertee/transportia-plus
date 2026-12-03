import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/routing_options.dart';
import 'package:transportia/utils/street_leg_limits.dart';

import '../support/plan_fixtures.dart';

const _limits = StreetLegLimits(
  first: Duration(minutes: 15),
  last: Duration(minutes: 15),
);

final _at = DateTime.utc(2026, 12, 4, 8);

/// A ride of 15 min between two street stretches, leaving [after] _at.
Itinerary _route({
  Duration after = Duration.zero,
  Duration firstWalk = const Duration(minutes: 5),
  Duration lastWalk = const Duration(minutes: 3),
  String? firstMode,
  String? lastMode,
  bool direct = false,
}) {
  final json = planItineraryJson(
    departure: _at.add(after),
    firstWalk: firstWalk,
    lastWalk: lastWalk,
  );
  final legs = (json['legs'] as List).cast<Map<String, dynamic>>();
  if (firstMode != null) legs.first['mode'] = firstMode;
  if (lastMode != null) legs.last['mode'] = lastMode;
  return Itinerary.fromJson(json, isDirect: direct);
}

void main() {
  group('StreetLegLimits', () {
    test('reads the last mile in use, linked or not', () {
      const linked = RoutingOptions(maxFirstMileTime: Duration(minutes: 10));
      expect(
        StreetLegLimits.of(linked).last,
        const Duration(minutes: 10),
        reason: 'the way back follows the way there',
      );
      final apart = linked.copyWith(
        lastMileSameAsFirst: false,
        maxLastMileTime: const Duration(minutes: 25),
      );
      expect(StreetLegLimits.of(apart).last, const Duration(minutes: 25));
    });

    test('cannot widen once both ends allow an hour', () {
      expect(_limits.canWiden, isTrue);
      expect(
        const StreetLegLimits(
          first: Duration(minutes: 60),
          last: Duration(minutes: 90),
        ).canWiden,
        isFalse,
      );
      expect(
        const StreetLegLimits(
          first: Duration(minutes: 90),
          last: Duration(minutes: 20),
        ).canWiden,
        isTrue,
      );
    });
  });

  group('overrunsOf', () {
    test('none within the limits', () {
      expect(overrunsOf(_route(), _limits), isEmpty);
    });

    test('under a minute past the limit is within it', () {
      final route = _route(lastWalk: const Duration(minutes: 15, seconds: 50));
      expect(overrunsOf(route, _limits), isEmpty);
    });

    test('the end that runs over, by how much', () {
      final route = _route(lastWalk: const Duration(minutes: 21));
      expect(overrunsOf(route, _limits), [
        const StreetOverrun(
          end: StreetEnd.destination,
          mode: 'WALK',
          length: Duration(minutes: 21),
          limit: Duration(minutes: 15),
        ),
      ]);
      expect(overrunsOf(route, _limits).single.overMinutes, 6);
    });

    test('both ends, start first, each against its own limit', () {
      final route = _route(
        firstWalk: const Duration(minutes: 17),
        firstMode: 'BIKE',
        lastWalk: const Duration(minutes: 22),
      );
      const limits = StreetLegLimits(
        first: Duration(minutes: 10),
        last: Duration(minutes: 20),
      );
      final overruns = overrunsOf(route, limits);
      expect(
        [for (final o in overruns) o.end],
        [StreetEnd.start, StreetEnd.destination],
      );
      expect([for (final o in overruns) o.mode], ['BIKE', 'WALK']);
      expect([for (final o in overruns) o.overMinutes], [7, 2]);
    });

    test('a journey with no transit has no station to reach', () {
      // All street legs: no ride splits them into two ends.
      final json = planItineraryJson(departure: _at, withEdgeWalks: false);
      final ride = (json['legs'] as List).single as Map<String, dynamic>;
      final walkOnly = Itinerary.fromJson({
        ...json,
        'legs': [
          <String, dynamic>{...ride, 'mode': 'WALK'},
        ],
      }, isDirect: true);
      expect(overrunsOf(walkOnly, _limits), isEmpty);
    });
  });

  group('longestOverruns', () {
    test('the longest at each end across routes', () {
      final routes = [
        _route(lastWalk: const Duration(minutes: 19)),
        _route(lastWalk: const Duration(minutes: 22)),
        _route(firstWalk: const Duration(minutes: 18)),
        _route(),
      ];
      final longest = longestOverruns(routes, _limits);
      expect(
        [for (final o in longest) o.end],
        [StreetEnd.start, StreetEnd.destination],
      );
      expect([for (final o in longest) o.lengthMinutes], [18, 22]);
    });

    test('empty when nothing runs over', () {
      expect(longestOverruns([_route()], _limits), isEmpty);
      expect(longestOverruns(const [], _limits), isEmpty);
    });
  });

  group('fasterBeyondLimits', () {
    final soonLong = _route(lastWalk: const Duration(minutes: 21));
    final laterShort = _route(after: const Duration(hours: 5));

    test('offers a longer walk that arrives first', () {
      expect(
        fasterBeyondLimits(
          wider: [soonLong],
          withinLimits: [laterShort],
          limits: _limits,
        ),
        [soonLong],
      );
    });

    test('not a route within the limits, even from the wider search', () {
      final soonShort = _route();
      expect(
        fasterBeyondLimits(
          wider: [soonShort],
          withinLimits: [laterShort],
          limits: _limits,
        ),
        isEmpty,
      );
    });

    test('not one that arrives together with a route within them', () {
      final same = _route(after: const Duration(minutes: 18));
      final long = _route(lastWalk: const Duration(minutes: 21));
      expect(long.endTime, same.endTime);
      expect(
        fasterBeyondLimits(
          wider: [long],
          withinLimits: [same],
          limits: _limits,
        ),
        isEmpty,
      );
    });

    test('not one that leaves earlier and arrives later', () {
      // Leaves first and walks 37 min, so it arrives after a route that
      // leaves 10 min later within the limits.
      final slow = _route(lastWalk: const Duration(minutes: 37));
      final quick = _route(after: const Duration(minutes: 10));
      expect(
        fasterBeyondLimits(
          wider: [slow],
          withinLimits: [quick],
          limits: _limits,
        ),
        isEmpty,
      );
    });

    test('not one leaving after every route within the limits', () {
      // The next page of those could beat it.
      final late = _route(
        after: const Duration(hours: 6),
        lastWalk: const Duration(minutes: 21),
      );
      expect(
        fasterBeyondLimits(
          wider: [late],
          withinLimits: [laterShort],
          limits: _limits,
        ),
        isEmpty,
      );
    });

    test('nothing to beat, nothing offered', () {
      expect(
        fasterBeyondLimits(
          wider: [soonLong],
          withinLimits: [],
          limits: _limits,
        ),
        isEmpty,
      );
      expect(
        fasterBeyondLimits(
          wider: [],
          withinLimits: [laterShort],
          limits: _limits,
        ),
        isEmpty,
      );
    });

    test('beatenBy names the route it beats', () {
      final laterStill = _route(after: const Duration(hours: 7));
      expect(beatenBy(soonLong, [laterStill, laterShort]), laterShort);
      expect(beatenBy(laterShort, [soonLong]), isNull);
    });
  });

  group('mergeByDeparture', () {
    test('places each route before the first leaving after it', () {
      final a = _route();
      final c = _route(after: const Duration(hours: 2));
      final b = _route(after: const Duration(hours: 1));
      final d = _route(after: const Duration(hours: 3));
      expect(mergeByDeparture([a, c], [b, d]), [a, b, c, d]);
    });

    test('keeps journeys without transit at the top', () {
      final direct = _route(after: const Duration(hours: 2), direct: true);
      final a = _route(after: const Duration(hours: 1));
      final early = _route();
      expect(mergeByDeparture([direct, a], [early]), [direct, early, a]);
    });

    test('into nothing', () {
      final a = _route();
      expect(mergeByDeparture(const [], [a]), [a]);
      expect(mergeByDeparture([a], const []), [a]);
    });
  });

  group('the warning when nothing was within the limits', () {
    StreetOverrun over(StreetEnd end, String mode, int minutes, int limit) =>
        StreetOverrun(
          end: end,
          mode: mode,
          length: Duration(minutes: minutes),
          limit: Duration(minutes: limit),
        );

    test('a walk from the station', () {
      final text = overLimitNoticeText([
        over(StreetEnd.destination, 'WALK', 22, 15),
      ], routeCount: 3);
      expect(text.title, 'Longer walk than you set');
      expect(
        text.body,
        'No stop is within 15 min on foot of your destination, so these '
        'routes walk up to 22 min from the station.',
      );
    });

    test('one route reads in the singular', () {
      final text = overLimitNoticeText([
        over(StreetEnd.start, 'BIKE', 17, 10),
      ], routeCount: 1);
      expect(text.title, 'Longer bike ride than you set');
      expect(
        text.body,
        'No stop is within 10 min by bike of your start, so this route '
        'cycles up to 17 min to the station.',
      );
    });

    test('every mode has its words', () {
      String title(String mode) => overLimitNoticeText([
        over(StreetEnd.start, mode, 30, 15),
      ], routeCount: 2).title;
      String body(String mode) => overLimitNoticeText([
        over(StreetEnd.start, mode, 30, 15),
      ], routeCount: 2).body;
      expect(title('CAR'), 'Longer drive than you set');
      expect(body('CAR'), contains('15 min by car'));
      expect(title('CAR_PARKING'), 'Longer drive than you set');
      expect(title('RENTAL'), 'Longer ride than you set');
      expect(body('RENTAL'), contains('on a shared vehicle'));
      expect(title('ODM'), 'Longer ride than you set');
      expect(body('ODM'), contains('15 min on demand'));
    });

    test('both ends by the same mode are plural', () {
      final text = overLimitNoticeText([
        over(StreetEnd.start, 'WALK', 18, 15),
        over(StreetEnd.destination, 'WALK', 22, 15),
      ], routeCount: 2);
      expect(text.title, 'Longer walks than you set');
      expect(text.body.split('\n'), hasLength(2));
    });

    test('both ends by different modes', () {
      final text = overLimitNoticeText([
        over(StreetEnd.start, 'BIKE', 17, 10),
        over(StreetEnd.destination, 'WALK', 22, 15),
      ], routeCount: 2);
      expect(text.title, 'Longer trips to and from the station than you set');
      expect(text.body.split('\n'), [
        'No stop is within 10 min by bike of your start, so these routes '
            'cycle up to 17 min to the station.',
        'No stop is within 15 min on foot of your destination, so these '
            'routes walk up to 22 min from the station.',
      ]);
    });
  });

  group('the offer of faster routes', () {
    test('says how much sooner, at what cost', () {
      final fast = _route(lastWalk: const Duration(minutes: 21));
      final beaten = _route(after: const Duration(hours: 5));
      final text = fasterRoutesNoticeText(
        fast: fast,
        beaten: beaten,
        limits: _limits,
      );
      // 5 h later, minus the 18 min more walking.
      expect(text.title, 'Arrive 4h 42m sooner with a longer walk');
      expect(
        text.body,
        startsWith(
          'Walking 21 min from the station, 6 over '
          'your limit, gets you there at ',
        ),
      );
      expect(text.body, endsWith(' instead of ${_hm(beaten.endTime)}.'));
    });

    test('both ends ran over', () {
      final fast = _route(
        firstWalk: const Duration(minutes: 17),
        firstMode: 'BIKE',
        lastWalk: const Duration(minutes: 21),
      );
      final beaten = _route(after: const Duration(hours: 1));
      final text = fasterRoutesNoticeText(
        fast: fast,
        beaten: beaten,
        limits: _limits,
      );
      expect(
        text.title,
        endsWith(
          'sooner with longer trips to and from the '
          'station',
        ),
      );
      expect(
        text.body,
        startsWith(
          'Cycling 17 min to the station, 2 over your limit, and '
          'walking 21 min from the station, 6 over your limit, gets you '
          'there at ',
        ),
      );
    });

    test('the same mode at both ends is plural', () {
      final fast = _route(
        firstWalk: const Duration(minutes: 17),
        lastWalk: const Duration(minutes: 21),
      );
      final beaten = _route(after: const Duration(hours: 1));
      expect(
        fasterRoutesNoticeText(
          fast: fast,
          beaten: beaten,
          limits: _limits,
        ).title,
        endsWith('sooner with longer walks'),
      );
    });
  });

  test('the tag over a route', () {
    expect(
      overrunTagText(
        const StreetOverrun(
          end: StreetEnd.destination,
          mode: 'WALK',
          length: Duration(minutes: 21, seconds: 30),
          limit: Duration(minutes: 15),
        ),
      ),
      '21 min walk at the end · 6 over your limit',
    );
    expect(
      overrunTagText(
        const StreetOverrun(
          end: StreetEnd.start,
          mode: 'BIKE',
          length: Duration(minutes: 17),
          limit: Duration(minutes: 10),
        ),
      ),
      '17 min bike ride at the start · 7 over your limit',
    );
  });

  test('formatGap', () {
    expect(formatGap(const Duration(minutes: 25)), '25 min');
    expect(formatGap(const Duration(minutes: 60)), '1h');
    expect(formatGap(const Duration(minutes: 272)), '4h 32m');
    expect(formatGap(Duration.zero), '0 min');
  });
}

String _hm(DateTime t) {
  final l = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.hour)}:${two(l.minute)}';
}
