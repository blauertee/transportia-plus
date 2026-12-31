import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/utils/times_of_copies.dart';

import '../support/evening_plans_fixture.dart' show delayRide;
import '../support/two_timetables_fixture.dart';

final _now = DateTime.utc(2026, 12, 30, 16);

/// [ride], checked now, as it runs by [others], each checked so long ago; null
/// was never.
Leg _running(Leg ride, List<(Leg, Duration?)> others) => withTimesOfCopies(
  onlyRides([ride]),
  checkedAt: _now,
  others: [
    for (final (other, ago) in others)
      (
        journey: onlyRides([other]),
        at: ago == null ? null : _now.subtract(ago),
      ),
  ],
).journey.legs.single;

/// [ride] by the trip id [id], so many minutes later than it says.
Leg _by(Leg ride, String id, int minutes) {
  final json = {
    ...ride.sourceJson!,
    'tripId': id,
    for (final end in ['from', 'to'])
      end: {...ride.sourceJson![end] as Map<String, dynamic>},
  };
  delayRide(json, Duration(minutes: minutes));
  return Leg.fromJson(json);
}

void main() {
  // RJX 66 on 30 December 2026: 13 minutes late into Linz by the German and the
  // Hungarian data, on time by the Austrian and the second German one, which
  // have no live times of it.
  final austrian = wholeRun('rjx66_at');
  final german = wholeRun('rjx66_delfi');
  final hungarian = wholeRun('rjx66_mav');
  final asLine90 = wholeRun('rjx66_line90');
  final silent = stretchOf(austrian, 'Meidling', 'Linz');
  const together = Duration.zero;

  group('the live times of a copy', () {
    test('are those of the same stretch', () {
      expect(silent.realTime, isFalse);
      final running = _running(silent, [
        (asLine90, together),
        (german, together),
      ]);
      expect(running.realTime, isTrue);
      expect(running.startTime, DateTime.utc(2026, 12, 30, 15, 46));
      expect(running.endTime, DateTime.utc(2026, 12, 30, 16, 56));
      expect(running.scheduledStartTime, silent.scheduledStartTime);
      expect(running.tripId, austrian.tripId);
      expect(running.to.track, '5A-F');
      expect(running.to.scheduledTrack, '5');
      // The snapshot says what the ride says.
      final read = Leg.fromJson(running.sourceJson!);
      expect(read.tripId, austrian.tripId);
      expect(read.endTime, running.endTime);
      expect(read.from.stopId, silent.from.stopId);
    });

    test('are not taken where it has its own, or the copy has none', () {
      final ride = stretchOf(german, 'Meidling', 'Linz');
      expect(_running(ride, [(hungarian, together)]), same(ride));
      expect(_running(silent, [(asLine90, together)]), same(silent));
    });

    test('are not taken from a ride that leaves out a part of it', () {
      final ride = stretchOf(austrian, 'Wien H', 'Linz');
      final from = stretchOf(german, 'Meidling', 'Linz');
      expect(_running(ride, [(from, together)]), same(ride));
    });

    test('are not taken from one that is cancelled', () {
      final swiss = stretchOf(wholeRun('ice107_ch'), 'Basel SBB', 'Bern');
      final other = stretchOf(wholeRun('ice107_delfi'), 'Basel SBB', 'Bern');
      expect(other.realTime, isTrue);
      expect(_running(swiss, [(other, together)]), same(swiss));
    });
  });

  group('only a check as new as its own', () {
    test('says how it runs', () {
      const justOlder = Duration(minutes: 2, seconds: 1);
      expect(_running(silent, [(german, kSameRound)]).realTime, isTrue);
      expect(_running(silent, [(german, justOlder)]), same(silent));
      expect(
        _running(silent, [(german, const Duration(hours: -1))]).realTime,
        isTrue,
        reason: 'a newer one always does',
      );
      expect(_running(silent, [(german, null)]), same(silent));
    });

    test('counts, the latest of them first', () {
      final (three, eight) = (_by(silent, 'x', 3), _by(silent, 'y', 8));
      const earlier = Duration(minutes: 1);
      DateTime end(List<(Leg, Duration?)> others) =>
          _running(silent, others).endTime;
      final (late3, late8) = (three.endTime, eight.endTime);
      expect(end([(three, earlier), (eight, together)]), late8);
      expect(end([(eight, together), (three, earlier)]), late8);
      expect(end([(three, together), (eight, earlier)]), late3);
      // The latest knows nothing of it: the one before does.
      expect(end([(three, earlier), (asLine90, together)]), late3);
      expect(
        end([(three, const Duration(hours: 1)), (eight, null)]),
        silent.endTime,
      );
    });

    test('and says since when that is', () {
      DateTime? since(List<(Leg, Duration)> others) => withTimesOfCopies(
        onlyRides([silent]),
        checkedAt: _now,
        others: [
          for (final (other, ago) in others)
            (journey: onlyRides([other]), at: _now.subtract(ago)),
        ],
      ).since;
      const earlier = Duration(minutes: 1);
      expect(since([(german, earlier)]), _now.subtract(earlier));
      expect(since([(asLine90, earlier)]), isNull);
      expect(since(const []), isNull);
    });
  });

  group('to be asked too', () {
    SavedTrip plan(String letter, Leg ride, {Duration? ago}) {
      final plan = SavedTrip.fromItinerary(
        itinerary: sentAs([ride]),
      ).asPlan(group: 'trip', letter: letter);
      return ago == null
          ? plan
          : plan.withLiveItinerary(plan.itinerary, at: _now.subtract(ago));
    }

    List<String?> asked(Leg own, List<SavedTrip> others) => [
      for (final plan in plansToAsk(sentAs([own]), others, checkedAt: _now))
        plan.letter,
    ];
    const hour = Duration(hours: 1);

    test('is a plan with the train under another id, once for each', () {
      expect(asked(silent, [plan('B', german, ago: hour)]), ['B']);
      expect(asked(silent, [plan('B', german)]), ['B'], reason: 'never');
      expect(
        asked(silent, [
          plan('B', german, ago: hour * 2),
          plan('C', german, ago: hour),
          plan('D', hungarian, ago: hour),
        ]),
        ['C', 'D'],
      );
    });

    test('is none that was just checked, by any plan with that id', () {
      expect(asked(silent, [plan('B', german, ago: kSameRound)]), isEmpty);
      expect(
        asked(silent, [
          plan('B', german, ago: hour),
          plan('C', german, ago: together),
        ]),
        isEmpty,
      );
    });

    test('is none where it would say nothing', () {
      // Its own live times, another train, its own id, not on it all the way.
      final live = stretchOf(german, 'Meidling', 'Linz');
      expect(asked(live, [plan('B', hungarian, ago: hour)]), isEmpty);
      expect(asked(silent, [plan('B', wholeRun('rjx866_at'))]), isEmpty);
      expect(asked(silent, [plan('B', austrian, ago: hour)]), isEmpty);
      expect(
        asked(stretchOf(austrian, 'Wien H', 'Linz'), [plan('B', live)]),
        isEmpty,
      );
      expect(asked(silent, const []), isEmpty);
    });
  });
}
