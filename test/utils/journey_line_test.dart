import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/utils/journey_line.dart';

import '../support/journey_fixtures.dart';
import '../support/line_fixtures.dart';
import '../support/plan_fixtures.dart';
import '../support/trip_plans_fixture.dart';

JourneyLine _line(
  Itinerary itinerary, {
  Duration after = const Duration(days: -1),
  bool isOver = false,
  bool showsAnyway = false,
}) => JourneyLine(
  itinerary,
  now: itinerary.startTime.add(after),
  isOver: isOver,
  showsAnyway: showsAnyway,
  fromName: 'Alexanderplatz',
  toName: 'Augustusplatz',
);

List<LineStepKind> _kinds(JourneyLine line) => [
  for (final step in line.steps) step.kind,
];

List<String> _names(JourneyLine line) => [
  for (final step in line.steps) step.isPlace ? step.name : step.ride!.mode,
];

/// [tripPlanA] with one of its rides cancelled.
Itinerary _cancelled(int leg) {
  final json = tripPlanA().sourceJson!;
  final ride = (json['legs'] as List)[leg] as Map<String, dynamic>;
  ride['cancelled'] = true;
  ride['realTime'] = true;
  return Itinerary.fromJson(json);
}

final _nine = DateTime.utc(2030, 6, 1, 9);

void main() {
  group('the steps of a journey', () {
    test('are a place and a ride in turn, from the start to the end', () {
      final line = _line(tripPlanA());
      expect(_names(line), [
        'Alexanderplatz',
        'S+U Alexanderplatz Bhf',
        'SUBURBAN',
        line.itinerary.legs[1].toName,
        'HIGHSPEED_RAIL',
        'Leipzig Hbf',
        'TRAM',
        'Leipzig, Augustusplatz',
        'Augustusplatz',
      ]);
      expect(_kinds(line), [
        LineStepKind.setOff,
        // The square and the station of its name are two places.
        LineStepKind.board,
        LineStepKind.ride,
        LineStepKind.change,
        LineStepKind.ride,
        LineStepKind.change,
        LineStepKind.ride,
        LineStepKind.walk,
        LineStepKind.finish,
      ]);
    });

    test('name a part of the station on the ride that leaves there', () {
      expect(_line(tripPlanA()).steps[6].part, 'Tram/Bus');
    });

    test('name a station once where the trip starts at it', () {
      final line = _line(
        journey(
          departure: _nine,
          rides: const [
            FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's1'),
          ],
        ),
      );
      expect(_kinds(line), [
        LineStepKind.setOff,
        LineStepKind.ride,
        LineStepKind.finish,
      ]);
      expect(line.steps.first.name, 'Berlin Hauptbahnhof');
      // The ride says when it leaves.
      expect(line.steps.first.time, isNull);
    });

    test('name another station in between', () {
      final line = _line(capturedItinerary('plan_same_departure'));
      final paris = line.steps.indexWhere((s) => s.name == 'Paris-Nord');
      expect(line.leadsElsewhere(paris), isTrue);
      expect(line.steps[paris + 1].name, 'Paris Est');
      expect(line.steps[paris + 1].time, isNull);
    });

    test('of a walk alone are its two ends', () {
      final all = tripPlanA();
      final line = _line(all.withLegs([all.legs.first]));
      expect(_kinds(line), [LineStepKind.setOff, LineStepKind.finish]);
      expect(line.steps.first.walkMinutes, 4);
    });

    test('of a walk alone take as long as its times are apart', () {
      JourneyLine walkOf(Duration length) => _line(
        Itinerary.fromJson(walkItineraryJson(departure: _nine, length: length)),
      );
      // 09:00 to 09:08, under a title of 8 minutes.
      final line = walkOf(const Duration(minutes: 8, seconds: 20));
      expect(line.steps.first.walkMinutes, 8);
      final short = walkOf(const Duration(seconds: 48));
      expect(short.steps.first.walkMinutes, 1);
    });

    test('of no legs are none', () {
      final line = _line(
        Itinerary(
          duration: 0,
          startTime: _nine,
          endTime: _nine,
          transfers: 0,
          legs: const [],
        ),
      );
      expect(line.steps, isEmpty);
      expect(line.nextRide, isNull);
      expect(line.backups, isEmpty);
    });
  });

  group('by bike, car or scooter', () {
    test('a bike at both ends is ridden, and has to come along', () {
      final line = _line(capturedItinerary('refresh_itinerary_bike'));
      expect(_names(line), [
        'Alexanderplatz',
        'BIKE',
        line.itinerary.legs[1].fromName,
        'SUBURBAN',
        line.itinerary.legs[1].toName,
        'BIKE',
        'Augustusplatz',
      ]);
      expect(line.takesBike(3), isTrue);
      expect(line.takesBike(1), isFalse);
      // It leaves when the rider does: the train is what comes next.
      expect(line.nextRide, 3);
    });

    test('a shared bike goes from station to station', () {
      final line = _line(capturedItinerary('refresh_itinerary_rental_swapped'));
      expect(line.steps[1].name, 'Oranienstraße / Adalbertstraße');
      final back = line.steps[3];
      expect(back.name, 'U Strausberger Platz / Karl-Marx-Allee');
      expect(back.note, 'Return the bike');
      expect(back.isNamed, isTrue);
    });

    test('a scooter left anywhere has no place of its own', () {
      final line = _line(capturedItinerary('refresh_itinerary_rental'));
      expect(_kinds(line).take(3), [
        LineStepKind.setOff,
        LineStepKind.ride,
        LineStepKind.change,
      ]);
      expect(line.steps[2].name, 'Park the scooter');
      expect(line.steps[2].isNamed, isFalse);
      expect(line.steps[2].stop, isNull);
    });
  });

  group('a journey that breaks', () {
    test('at a missed change is folded from the ride after it', () {
      final line = _line(tripPlanALate(9), after: const Duration(minutes: 12));
      expect(line.missedAt, 3);
      expect(line.lostFrom, 4);
      expect(line.lostRide, 4);
      expect(line.isOff, isTrue);
      expect(line.isLost(3), isFalse);
      expect(line.isLost(8), isTrue);
      expect(line.stretchOf(3), isNull);
      expect(line.nextRide, isNull);
    });

    test('shown anyway runs on to its end', () {
      final line = _line(
        tripPlanALate(9),
        after: const Duration(minutes: 5),
        showsAnyway: true,
      );
      expect(line.isOff, isFalse);
      expect(line.isBreak(3), isTrue);
      expect(line.isLost(4), isFalse);
      expect(line.isOutOfReach(5), isFalse);
      expect(line.stretchOf(3)!.there, lessThan(0));
    });

    test('at a cancelled ride can be shown, but not reached', () {
      final line = _line(_cancelled(3), showsAnyway: true);
      expect(line.missedAt, isNull);
      expect(line.lostRide, 4);
      expect(line.isOff, isTrue);
      expect(line.isOutOfReach(4), isFalse);
      expect(line.isOutOfReach(5), isTrue);
    });

    test('at the first ride is folded from the station it leaves from', () {
      final line = _line(_cancelled(1));
      expect(line.lostFrom, 1);
      expect(line.lostRide, 2);
    });

    test('and is over breaks no more', () {
      final line = _line(tripPlanALate(9), isOver: true);
      expect(line.lostFrom, isNull);
      expect(line.isLost(8), isFalse);
    });
  });

  group('the way to the first ride', () {
    Itinerary early(int minutes) => capturedItinerary(
      'refresh_itinerary_bike',
      edit: (legs) => leavesEarlier(legs[1], minutes),
    );

    test('is lost once the rider is on it and the train leaves first', () {
      final line = _line(early(2), after: const Duration(minutes: 5));
      expect(line.missedAt, 2);
      expect(line.lostRide, 3);
    });

    test('is not before that: they can leave sooner', () {
      expect(
        _line(early(2), after: const Duration(minutes: -5)).lostFrom,
        isNull,
      );
    });

    test('is fine where the train waits', () {
      expect(
        _line(early(0), after: const Duration(minutes: 5)).lostFrom,
        isNull,
      );
    });

    test('is tight where only the planner’s margin is gone', () {
      final itinerary = capturedItinerary(
        'plan_trip_plans',
        edit: (legs) {
          // A walk of a minute that the planner gives four.
          legs.first['distance'] = 70.0;
          leavesEarlier(legs[1], 2);
        },
      );
      final line = _line(itinerary, after: const Duration(minutes: 1));
      expect(line.lostFrom, isNull);
      expect(line.stretchOf(0)!.isTight, isTrue);
    });
  });

  group('what stands between two rings', () {
    test('counts the time there is, and the walk in it', () {
      final stretch = _line(tripPlanA()).stretchOf(3)!;
      expect(stretch.there, 3);
      expect(stretch.onFoot, 1);
      expect(stretch.isTight, isFalse);
    });

    test('is tight where the change got shorter and is only just enough', () {
      expect(_line(tripPlanALate(1)).stretchOf(3)!.isTight, isTrue);
    });

    test('ends at the last place', () {
      final line = _line(tripPlanA());
      expect(line.stretchOf(line.steps.length - 1), isNull);
    });
  });

  group('a backup', () {
    test('is offered at every change that is still to be made', () {
      expect(_line(tripPlanA()).backups, {3, 5});
      expect(_line(tripPlanA(), after: const Duration(minutes: 60)).backups, {
        5,
      });
    });

    test('is offered up to the change that breaks, and at none past it', () {
      // The change at Leipzig is the one that breaks.
      final line = _line(
        tripPlanALate(9, ride: 3),
        after: const Duration(minutes: 5),
      );
      expect(line.backups, {3, 5});
      expect(
        _line(tripPlanALate(9), after: const Duration(minutes: 5)).backups,
        {3},
      );
    });

    test('is not offered at a change that is behind', () {
      final line = _line(tripPlanA(), after: const Duration(minutes: 60));
      expect(line.offersBackup(3), isFalse);
      expect(line.offersBackup(5), isTrue);
    });
  });

  group('two rides with no walk between', () {
    Itinerary bare({required bool interlined}) {
      final json = journeyJson(
        departure: _nine,
        rides: const [
          FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's1'),
          FixtureRide(alexanderplatz, ostkreuz, tripId: 's2'),
        ],
      );
      final legs = json['legs'] as List..removeAt(1);
      (legs[1] as Map)['interlineWithPreviousLeg'] = interlined;
      return Itinerary.fromJson(json);
    }

    test('are a change on different trains', () {
      final line = _line(bare(interlined: false));
      expect(line.steps[2].staysSeated, isFalse);
      expect(line.offersBackup(2), isTrue);
    });

    test('are none where the train goes on as another', () {
      final line = _line(bare(interlined: true));
      expect(line.steps[2].staysSeated, isTrue);
      expect(line.offersBackup(2), isFalse);
    });
  });

  test('another way leaves where a ride is got off, and a leg starts at a '
      'place', () {
    final line = _line(tripPlanA());
    expect(line.placeAfter(line.itinerary.legs[1]), 3);
    expect(line.rideLike(line.itinerary.legs[3]), 4);
    expect(line.placeOfLeg(0), 0);
    expect(line.placeOfLeg(1), 1);
    expect(line.placeOfLeg(3), 3);
  });

  test('on its way it opens at the step before the one the clock is in', () {
    int? opening(Duration after) =>
        _line(tripPlanA(), after: after).openingStep;
    final ice = tripPlanA().legs[3];
    final start = tripPlanA().startTime;
    expect(opening(const Duration(minutes: -5)), isNull);
    // On the way to the first ride there is nothing before.
    expect(opening(const Duration(minutes: 1)), isNull);
    final aboard = ice.startTime.difference(start) + const Duration(minutes: 5);
    // The change to the ICE, which it is on.
    expect(opening(aboard), 3);
    expect(
      _line(
        tripPlanA(),
        after: const Duration(days: 1),
        isOver: true,
      ).openingStep,
      isNull,
    );
  });

  test('a track is awaited where a train leaves or gets in, until then', () {
    final line = _line(tripPlanA());
    final awaited = [
      for (final (i, step) in line.steps.indexed)
        if (line.awaitsTrack(i)) step.name,
    ];
    // The S5 leaves, as its track is known where it gets in, and the ICE gets
    // in. The tram has none at either end.
    expect(awaited, ['', 'Leipzig Hbf']);
    final after = _line(tripPlanA(), after: const Duration(days: 1));
    expect([
      for (var i = 0; i < after.steps.length; i++) after.awaitsTrack(i),
    ], isNot(contains(true)));
  });
}
