import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_journey.dart';
import 'package:transportia/models/saved_trip.dart';

import '../support/joined_trip_fixture.dart';
import '../support/journey_fixtures.dart';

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

  test('a part two plans name goes by the one that rides it', () {
    final id = SavedTrip.idOf(onward[0])!;
    // Joined from Plan A, B and C took over the parts it names.
    expect([for (final plan in plans) plan.covers(id)], everyElement(isTrue));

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
