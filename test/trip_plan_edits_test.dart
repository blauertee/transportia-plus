import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/models/trip_group.dart';
import 'package:transportia/utils/trip_plan_edits.dart';

import 'support/plan_fixtures.dart';

final _base = DateTime.utc(2030, 6, 1, 9);

/// A connection leaving [minutes] after the base time, on its own trip id.
SavedTrip _plan(String name, {int minutes = 0, String? label}) =>
    SavedTrip.fromItinerary(
      itinerary: Itinerary.fromJson(
        planItineraryJson(
          tripId: 'trip-$name',
          departure: _base.add(Duration(minutes: minutes)),
        ),
      ),
      label: label,
    );

/// Letters by connection name, for the group [of] belongs to.
Map<String, String?> _letters(List<SavedTrip> trips, SavedTrip of) {
  final group = trips.firstWhere((t) => t.id == of.id).group;
  return {
    for (final t in trips)
      if (t.group == group)
        t.id.split('#').last.replaceFirst('trip-', ''): t.letter,
  };
}

void main() {
  group('saving', () {
    test('a first save is a plain trip, its own group, no letter', () {
      final trips = <SavedTrip>[];
      final a = _plan('a');
      final change = TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, a));

      expect(trips.single.group, a.id);
      expect(trips.single.letter, isNull);
      expect(change.mainChanged, {a.id});
    });

    test('a second plan makes the first Plan A and itself B', () {
      final trips = <SavedTrip>[];
      final a = _plan('a');
      final b = _plan('b', minutes: 60);
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, a));
      final change = TripPlanEdits.apply(
        trips,
        (l) => TripPlanEdits.add(l, b, into: a.id),
      );

      expect(_letters(trips, a), {'a': 'A', 'b': 'B'});
      // Plan A is the same connection: the calendar has nothing to do.
      expect(change.isEmpty, isTrue);
    });

    test('a plan that leaves earlier than A still gets the next letter', () {
      final trips = <SavedTrip>[];
      final a = _plan('a', minutes: 60);
      final early = _plan('early');
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, a));
      TripPlanEdits.apply(
        trips,
        (l) => TripPlanEdits.add(l, early, into: a.id),
      );

      expect(_letters(trips, a), {'a': 'A', 'early': 'B'});
    });

    test('a plan takes the trip name', () {
      final trips = <SavedTrip>[];
      final a = _plan('a', label: 'Leipzig');
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, a));
      TripPlanEdits.apply(
        trips,
        (l) => TripPlanEdits.add(l, _plan('b'), into: a.id),
      );

      expect(trips.map((t) => t.label), everyElement('Leipzig'));
    });

    test('saving a saved connection again keeps its letter and name', () {
      final trips = <SavedTrip>[];
      final a = _plan('a', label: 'Leipzig');
      final b = _plan('b');
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, a));
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, b, into: a.id));
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, b));

      expect(trips, hasLength(2));
      expect(_letters(trips, a), {'a': 'A', 'b': 'B'});
    });

    test('a connection is in one trip: saving it into another moves it', () {
      final trips = <SavedTrip>[];
      final a = _plan('a');
      final b = _plan('b');
      final other = _plan('other', minutes: 300);
      for (final edit in [
        (List<SavedTrip> l) => TripPlanEdits.add(l, a),
        (List<SavedTrip> l) => TripPlanEdits.add(l, b, into: a.id),
        (List<SavedTrip> l) => TripPlanEdits.add(l, other),
        (List<SavedTrip> l) => TripPlanEdits.add(l, b, into: other.id),
      ]) {
        TripPlanEdits.apply(trips, edit);
      }

      expect(trips, hasLength(3));
      expect(_letters(trips, a), {'a': null});
      expect(_letters(trips, other), {'other': 'A', 'b': 'B'});
    });

    test('into a trip that does not exist makes a trip of its own', () {
      final trips = <SavedTrip>[];
      final a = _plan('a');
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, a, into: 'gone'));

      expect(trips.single.group, a.id);
    });
  });

  group('removing', () {
    List<SavedTrip> abc() {
      final trips = <SavedTrip>[];
      final a = _plan('a', minutes: 10);
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, a));
      TripPlanEdits.apply(
        trips,
        (l) => TripPlanEdits.add(l, _plan('b', minutes: 90), into: a.id),
      );
      TripPlanEdits.apply(
        trips,
        (l) => TripPlanEdits.add(l, _plan('c', minutes: 40), into: a.id),
      );
      return trips;
    }

    test('removing B leaves A and C; letters never close up', () {
      final trips = abc();
      final b = trips.firstWhere((t) => t.letter == 'B');
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.remove(l, b.id));

      expect(_letters(trips, trips.first), {'a': 'A', 'c': 'C'});
    });

    test('a new plan after a removal takes the first free letter', () {
      final trips = abc();
      final b = trips.firstWhere((t) => t.letter == 'B');
      final a = trips.firstWhere((t) => t.letter == 'A');
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.remove(l, b.id));
      TripPlanEdits.apply(
        trips,
        (l) => TripPlanEdits.add(l, _plan('d'), into: a.group),
      );

      expect(_letters(trips, a), {'a': 'A', 'c': 'C', 'd': 'B'});
    });

    test('removing A makes the next plan Plan A', () {
      final trips = abc();
      final a = trips.firstWhere((t) => t.letter == 'A');
      final change = TripPlanEdits.apply(
        trips,
        (l) => TripPlanEdits.remove(l, a.id),
      );

      // Though C (40 min) leaves before B (90 min): the order is the rider's.
      expect(_letters(trips, trips.first), {'b': 'A', 'c': 'C'});
      expect(change.mainChanged, {a.group});
      expect(change.removed, isEmpty);
    });

    test('the last plan left is a plain trip, no letter', () {
      final trips = abc();
      for (final letter in ['B', 'C']) {
        final plan = trips.firstWhere((t) => t.letter == letter);
        TripPlanEdits.apply(trips, (l) => TripPlanEdits.remove(l, plan.id));
      }

      expect(trips.single.letter, isNull);
    });

    test('removing a trip removes every plan and reports it', () {
      final trips = abc();
      final group = trips.first.group;
      final change = TripPlanEdits.apply(
        trips,
        (l) => TripPlanEdits.removeGroup(l, group),
      );

      expect(trips, isEmpty);
      expect(change.removed, {group});
    });

    test('removing what is not saved changes nothing', () {
      final trips = abc();
      final change = TripPlanEdits.apply(
        trips,
        (l) => TripPlanEdits.remove(l, 'nothing'),
      );
      expect(change.isEmpty, isTrue);
      expect(trips, hasLength(3));
    });
  });

  group('choosing', () {
    test('Make it Plan A swaps two letters and reports a new Plan A', () {
      final trips = <SavedTrip>[];
      final a = _plan('a');
      final b = _plan('b');
      final c = _plan('c');
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, a));
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, b, into: a.id));
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, c, into: a.id));
      final change = TripPlanEdits.apply(
        trips,
        (l) => TripPlanEdits.makeMain(l, c.id),
      );

      expect(_letters(trips, a), {'a': 'C', 'b': 'B', 'c': 'A'});
      expect(change.mainChanged, {a.id});
    });

    group('another order', () {
      (List<SavedTrip>, SavedTrip) trip() {
        final trips = <SavedTrip>[];
        final a = _plan('a');
        TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, a));
        for (final name in ['b', 'c', 'd']) {
          TripPlanEdits.apply(
            trips,
            (l) => TripPlanEdits.add(l, _plan(name), into: a.id),
          );
        }
        return (trips, a);
      }

      String idOf(String name) => _plan(name).id;

      test('gives the letters out down the list', () {
        final (trips, a) = trip();
        final change = TripPlanEdits.apply(
          trips,
          (l) => TripPlanEdits.orderPlans(l, a.id, [
            for (final name in ['c', 'a', 'b', 'd']) idOf(name),
          ]),
        );
        expect(_letters(trips, a), {'a': 'B', 'b': 'C', 'c': 'A', 'd': 'D'});
        expect(change.mainChanged, {a.id});
      });

      test('keeps the letters there are, and plans it is not told of', () {
        final (trips, a) = trip();
        TripPlanEdits.apply(trips, (l) => TripPlanEdits.remove(l, idOf('b')));
        final change = TripPlanEdits.apply(
          trips,
          (l) =>
              TripPlanEdits.orderPlans(l, a.id, [idOf('a'), idOf('d'), 'gone']),
        );
        expect(_letters(trips, a), {'a': 'A', 'c': 'D', 'd': 'C'});
        expect(change.isEmpty, isTrue);
      });
    });

    test('Keep only this plan leaves a plain trip', () {
      final trips = <SavedTrip>[];
      final a = _plan('a');
      final b = _plan('b');
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, a));
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, b, into: a.id));
      final change = TripPlanEdits.apply(
        trips,
        (l) => TripPlanEdits.keepOnly(l, b.id),
      );

      expect(trips.single.id, b.id);
      expect(trips.single.letter, isNull);
      // The trip goes on under its group; its Plan A is now b.
      expect(trips.single.group, a.id);
      expect(change.mainChanged, {a.id});
    });

    test(
      'moving Plan A out gives it a trip of its own, beside the old one',
      () {
        final trips = <SavedTrip>[];
        final a = _plan('a');
        final b = _plan('b');
        TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, a));
        TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, b, into: a.id));
        final change = TripPlanEdits.apply(
          trips,
          (l) => TripPlanEdits.move(l, a.id),
        );

        final moved = trips.firstWhere((t) => t.id == a.id);
        final left = trips.firstWhere((t) => t.id == b.id);
        expect(moved.group, isNot(left.group));
        expect(moved.letter, isNull);
        expect(left.letter, isNull);
        expect(change.mainChanged, {a.id, moved.group});
      },
    );

    test('renaming names every plan of the trip, and only that trip', () {
      final trips = <SavedTrip>[];
      final a = _plan('a');
      final b = _plan('b');
      final other = _plan('other');
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, a));
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, b, into: a.id));
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, other));
      TripPlanEdits.apply(
        trips,
        (l) => TripPlanEdits.rename(l, b.id, 'Leipzig'),
      );

      final labels = {for (final t in trips) t.id: t.label};
      expect(labels[a.id], 'Leipzig');
      expect(labels[b.id], 'Leipzig');
      expect(labels[other.id], isNull);
    });
  });

  group('letters', () {
    test('run A to Z, then on as numbers', () {
      final used = {
        for (var c = 'A'.codeUnitAt(0); c <= 'Z'.codeUnitAt(0); c++)
          String.fromCharCode(c),
      };
      expect(TripPlanEdits.nextLetter({}), 'A');
      expect(TripPlanEdits.nextLetter({'A', 'C'}), 'B');
      expect(TripPlanEdits.nextLetter(used), '27');
    });
  });

  group('TripGroup', () {
    test('groups plans, A first, trips by when Plan A leaves', () {
      final trips = <SavedTrip>[];
      final late = _plan('late', minutes: 600);
      final a = _plan('a', minutes: 60);
      final b = _plan('b', minutes: 0);
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, late));
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, a));
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, b, into: a.id));

      final groups = TripGroup.fromTrips(trips);
      expect(groups.map((g) => g.main.id), [a.id, late.id]);
      expect(groups.first.plans.map((p) => p.letter), ['A', 'B']);
      expect(groups.first.hasPlans, isTrue);
      expect(groups.last.hasPlans, isFalse);
    });

    test('a trip is past only once its last plan has arrived', () {
      final trips = <SavedTrip>[];
      final a = _plan('a');
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, a));
      TripPlanEdits.apply(
        trips,
        (l) => TripPlanEdits.add(l, _plan('b', minutes: 120), into: a.id),
      );
      final group = TripGroup.fromTrips(trips).single;

      final afterA = a.arrivalTime.add(const Duration(minutes: 1));
      expect(group.isPastAt(afterA), isFalse);
      expect(
        group.isPastAt(group.lastArrival.add(const Duration(minutes: 1))),
        isTrue,
      );
    });
  });

  group('replacing', () {
    test('a plan joined on to keeps its trip, letter and name', () {
      final a = _plan('a', label: 'Holiday');
      final b = _plan('b', minutes: 20);
      final trips = <SavedTrip>[];
      TripPlanEdits.apply(trips, (l) {
        TripPlanEdits.add(l, a);
        TripPlanEdits.add(l, b, into: a.id);
      });
      final longer = _plan('b-longer', minutes: 20);

      final change = TripPlanEdits.apply(
        trips,
        (l) => TripPlanEdits.replace(l, {b.id: longer}),
      );

      final replaced = trips.firstWhere((t) => t.id == longer.id);
      expect(trips, hasLength(2));
      expect(replaced.group, a.id);
      expect(replaced.letter, 'B');
      expect(replaced.label, 'Holiday');
      expect(change.mainChanged, isEmpty);
    });

    test('replacing Plan A tells the calendar', () {
      final a = _plan('a');
      final trips = <SavedTrip>[];
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, a));

      final change = TripPlanEdits.apply(
        trips,
        (l) => TripPlanEdits.replace(l, {a.id: _plan('a-longer')}),
      );

      expect(trips.single.group, a.id);
      expect(change.mainChanged, {a.id});
    });

    test('a plan no longer saved is left out', () {
      final a = _plan('a');
      final trips = <SavedTrip>[];
      TripPlanEdits.apply(trips, (l) => TripPlanEdits.add(l, a));

      TripPlanEdits.apply(
        trips,
        (l) => TripPlanEdits.replace(l, {'gone': _plan('x')}),
      );

      expect(trips.single.id, a.id);
    });

    test('a replacement saved elsewhere moves here, once', () {
      final a = _plan('a');
      final x = _plan('x', minutes: 90);
      final trips = <SavedTrip>[];
      TripPlanEdits.apply(trips, (l) {
        TripPlanEdits.add(l, a);
        TripPlanEdits.add(l, x);
      });

      TripPlanEdits.apply(trips, (l) => TripPlanEdits.replace(l, {a.id: x}));

      expect(trips, hasLength(1));
      expect(trips.single.id, x.id);
      expect(trips.single.group, a.id);
    });
  });
}
