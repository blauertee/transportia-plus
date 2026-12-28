import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_journey.dart';
import 'package:transportia/models/saved_trip.dart';

import '../support/joined_trip_fixture.dart';
import '../support/journey_fixtures.dart';
import '../support/leipzig_trip_fixture.dart';

final _day = DateTime.utc(2030, 6, 1);

SavedJourney? _find(Iterable<SavedTrip> saved, Itinerary journey) =>
    SavedJourney.find(saved, SavedTrip.idOf(journey), journey);

void main() {
  late List<SavedTrip> plans;
  late SavedTrip a, b, c;
  final onward = toMuenchen(_day);

  setUp(() async {
    plans = await joinedPlans(_day);
    [a, b, c] = plans;
  });

  test('a journey saved as a plan is that whole plan', () {
    for (final plan in plans) {
      final journey = _find(plans, plan.itinerary)!;
      expect(journey.plan, same(plan));
      expect(journey.isWhole, isTrue);
      expect(journey.group.plans, plans);
    }
  });

  test('a journey joined on to a plan is a part of it, from where the plan '
      'changes to it', () {
    final journey = _find(plans, onward[2])!;
    expect(journey.plan, same(c));
    expect(journey.isWhole, isFalse);
    expect(journey.group.plans, plans);
    // The ride from Berlin, the change, then the ride the journey starts on.
    expect(journey.firstLeg, 2);
    expect(c.itinerary.legs[2].tripId, onward[2].legs.first.tripId);
  });

  test('a plan branching off another names only the parts it rides', () {
    final [first, second, third] = [
      for (final journey in onward) SavedTrip.idOf(journey),
    ];
    // Each takes the trip to Leipzig, and goes on from there its own way.
    final start = SavedTrip.idOf(toLeipzig(_day));
    expect(a.parts, [start, first]);
    expect(b.parts, [start, second]);
    expect(c.parts, [start, third]);
  });

  test('a part two plans name, stored before 1.0.7, goes by the one that '
      'rides it', () {
    [a, b, c] = asBranchedIn106(plans);
    final id = SavedTrip.idOf(onward[0])!;
    expect([
      for (final plan in [a, b, c]) plan.covers(id),
    ], everyElement(isTrue));

    for (final order in [
      [a, b, c],
      [c, b, a],
    ]) {
      final journey = _find(order, onward[0])!;
      expect(journey.plan, same(a));
      expect(journey.firstLeg, 2);
    }
  });

  test('with the plan that rides it removed, it still goes by a plan naming '
      'it, at no leg of it', () {
    [a, b, c] = asBranchedIn106(plans);
    final journey = _find([b, c], onward[0])!;
    expect(journey.plan, same(b));
    expect(journey.isWhole, isFalse);
    expect(journey.firstLeg, isNull);
  });

  test('a removed plan is saved no more, nor is its part', () {
    expect(_find([a, b], c.itinerary), isNull);
    expect(_find([a, b], onward[2]), isNull);
  });

  test('a journey not saved, or one that cannot be, is not found', () {
    final other = journey(
      departure: _day.add(const Duration(hours: 15)),
      rides: const [FixtureRide(leipzig, muenchen, tripId: 'ice999')],
    );
    expect(_find(plans, other), isNull);
    expect(_find(const [], a.itinerary), isNull);
    expect(SavedJourney.find(plans, null, other), isNull);
  });

  test('a walk to its first ride is the change to it in the plan', () {
    final walked = journey(
      departure: onward[2].startTime.subtract(const Duration(minutes: 5)),
      rides: const [
        FixtureRide(
          leipzig,
          nuernberg,
          tripId: 'ice602',
          length: Duration(minutes: 110),
        ),
      ],
      start: leipzig.north(200, 'Hotel'),
    );
    final plan = SavedTrip.fromItinerary(
      itinerary: c.itinerary,
      parts: [SavedTrip.idOf(walked)!],
    );
    expect(_find([plan], walked)!.firstLeg, 1);
  });

  test('a plan whose rides were renumbered is still that whole plan, and '
      'its part still a part', () {
    final renumbered = c.withRenumberedRides(const {
      'ice500': 'new500',
      'ice602': 'new602',
      'ice702': 'new702',
    });
    final asFoundNow = _find([renumbered], renumbered.itinerary)!;
    expect(SavedTrip.idOf(renumbered.itinerary), isNot(renumbered.id));
    expect(asFoundNow.isWhole, isTrue);

    final part = _find([renumbered], onward[2])!;
    expect(part.isWhole, isFalse);
    expect(part.firstLeg, 2);
  });

  test('a plan whose id ends elsewhere than its journey is found by that '
      'journey, as the whole plan', () {
    final plan = SavedTrip.fromItinerary(
      itinerary: a.itinerary,
      // The tram stop outside, as 1.0.6 took it from another plan's way.
      toLat: muenchen.lat + 0.0006,
      toLon: muenchen.lon,
      parts: [...a.parts, SavedTrip.idOf(a.itinerary)!],
    );
    expect(plan.id, isNot(SavedTrip.idOf(plan.itinerary)));
    final whole = _find([plan], a.itinerary)!;
    expect(whole.isWhole, isTrue);
    expect(whole.startsPlan, isTrue);
    expect(whole.endsPlan, isTrue);
    expect(_find([plan], onward[0])!.isWhole, isFalse);
  });

  test('the plan as it was before it went further is a part of it, however '
      'little was added', () {
    final before = toLeipzig(_day);
    final id = SavedTrip.idOf(before)!;
    SavedTrip further(Itinerary itinerary) =>
        SavedTrip.fromItinerary(itinerary: itinerary, parts: [id]);
    Itinerary leavingAtNine(List<FixtureRide> rides, {FixturePlace? end}) =>
        journey(
          departure: _day.add(const Duration(hours: 9)),
          rides: rides,
          end: end,
        );
    // By another train, by staying on the same one, and on foot.
    final changes = further(a.itinerary);
    final staysOn = further(
      leavingAtNine(const [
        FixtureRide(
          berlin,
          nuernberg,
          tripId: 'ice500',
          length: Duration(hours: 3),
        ),
      ]),
    );
    final walks = further(
      leavingAtNine(const [
        FixtureRide(
          berlin,
          leipzig,
          tripId: 'ice500',
          length: Duration(minutes: 75),
        ),
      ], end: leipzig.north(400, 'Café')),
    );
    for (final plan in [changes, staysOn, walks]) {
      final part = _find([plan], before)!;
      expect(part.isWhole, isFalse);
      expect(part.firstLeg, 0);
      expect(part.startsPlan, isTrue);
    }
    expect(_find([changes], before)!.endsPlan, isFalse);
    expect(_find([staysOn], before)!.endsPlan, isFalse);
  });

  test('a journey the plan leaves before its end is not in the trip, though '
      'the plan goes to the same place by another ride', () {
    final picked = iceToAugustusplatz(_day, 8, 29);
    final joined = journey(
      departure: picked.startTime,
      rides: const [
        FixtureRide(
          hauptbahnhof,
          leipzigHbf,
          tripId: 'ice505',
          length: Duration(minutes: 72),
          changeAfter: Duration(minutes: 66),
        ),
        FixtureRide(leipzigTram, augustusplatz, tripId: 'tram11'),
      ],
    );
    final plan = SavedTrip.fromItinerary(
      itinerary: joined,
      parts: [SavedTrip.idOf(picked)!],
    );
    expect(_find([plan], picked), isNull);
    expect(_find([plan], joined)!.isWhole, isTrue);
    // The ICE alone is taken all its way.
    final ice = iceToLeipzigHbf(_day, 8, 29);
    final ofIce = SavedTrip.fromItinerary(
      itinerary: joined,
      parts: [SavedTrip.idOf(ice)!],
    );
    expect(_find([ofIce], ice)!.isWhole, isFalse);
  });

  test('nor is one that starts with a way the plan does not take', () {
    Itinerary from(FixturePlace start) => journey(
      departure: onward[2].startTime.subtract(const Duration(minutes: 5)),
      rides: const [
        FixtureRide(
          leipzig,
          nuernberg,
          tripId: 'ice602',
          length: Duration(minutes: 110),
        ),
      ],
      start: start,
    );
    bool isIn(Itinerary part) =>
        _find([
          SavedTrip.fromItinerary(
            itinerary: c.itinerary,
            parts: [SavedTrip.idOf(part)!],
          ),
        ], part) !=
        null;

    expect(isIn(from(leipzig.north(190, 'Hotel'))), isTrue);
    expect(isIn(from(leipzig.north(600, 'Hotel'))), isFalse);
    // A stop nearby is passed through on the change.
    expect(isIn(from(leipzigTram)), isTrue);
  });

  test('a journey joined on ends its plan, and does not start it', () {
    final part = _find(plans, onward[2])!;
    expect(part.startsPlan, isFalse);
    expect(part.endsPlan, isTrue);
  });

  test('a journey without rides is a part, at no leg', () {
    final walk = Itinerary.fromJson({
      ...onward[0].sourceJson!,
      'legs': [onward[0].sourceJson!['legs'][1]],
    });
    final plan = SavedTrip.fromItinerary(
      itinerary: a.itinerary,
      parts: [SavedTrip.idOf(walk)!],
    );
    expect(_find([plan], walk)!.firstLeg, isNull);
  });
}
