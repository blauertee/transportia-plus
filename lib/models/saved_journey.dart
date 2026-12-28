import '../utils/ride_match.dart';
import 'itinerary.dart';
import 'saved_trip.dart';
import 'trip_group.dart';

/// How a journey is saved: as which plan of which trip, and whether it is
/// that whole plan or a part of it (joined on to it).
///
/// The one place this is looked up. Every screen that shows a journey asks
/// here, so they agree on what a save, a backup and Open mean for it;
/// `test/saved_journey_guard_test.dart` fails on comparing ids by hand.
class SavedJourney {
  SavedJourney._(this._saved, this.plan, String id, Itinerary journey)
    : isWhole = plan.isWholly(id, journey),
      firstLeg = _firstLegIn(plan.itinerary, journey),
      _journey = journey;

  /// How [journey], which would be saved under [id], is among [saved]; null
  /// when it is not, or cannot be (an [id] of null).
  ///
  /// A plan it is wholly saved as goes before one it is a part of, and among
  /// those, one that really rides the journey goes first: plans stored
  /// before 1.0.7 may name parts of the plan they branch off.
  ///
  /// A plan that takes its rides but not all of its way was joined to it
  /// where the journey itself went on: that journey is not in the trip.
  static SavedJourney? find(
    Iterable<SavedTrip> saved,
    String? id,
    Itinerary journey,
  ) {
    if (id == null) return null;
    final covering = [
      for (final plan in saved)
        if (plan.covers(id) &&
            (plan.isWholly(id, journey) ||
                !leavesOutAnEnd(plan.itinerary, journey)))
          plan,
    ];
    if (covering.isEmpty) return null;
    final plan =
        covering.where((plan) => plan.id == id).firstOrNull ??
        covering.where((plan) => plan.isWholly(id, journey)).firstOrNull ??
        covering
            .where((plan) => _firstLegIn(plan.itinerary, journey) != null)
            .firstOrNull ??
        covering.first;
    return SavedJourney._(saved, plan, id, journey);
  }

  final Iterable<SavedTrip> _saved;
  final Itinerary _journey;

  final SavedTrip plan;

  /// The journey is [plan] itself, not only a part of it.
  final bool isWhole;

  /// The leg of [plan] the journey starts with; null when [plan] does not
  /// take its rides.
  final int? firstLeg;

  /// Whether the journey starts where [plan] does, so that somewhere to
  /// come from is the same question for both.
  bool get startsPlan {
    if (isWhole) return true;
    final own = ridesOf(plan.itinerary);
    final rides = ridesOf(_journey);
    return whereTaken(own, rides) == 0 && sameDeparture(own.first, rides.first);
  }

  /// Whether it ends where [plan] does, as [startsPlan].
  bool get endsPlan {
    if (isWhole) return true;
    final own = ridesOf(plan.itinerary);
    final rides = ridesOf(_journey);
    final at = whereTaken(own, rides);
    return at != null &&
        at + rides.length == own.length &&
        sameArrival(own.last, rides.last);
  }

  /// The trip [plan] is one of, with all its plans.
  late final TripGroup group = TripGroup.fromTrips(
    _saved,
  ).firstWhere((group) => group.id == plan.group);
}

/// The leg of [plan] that [journey] starts with, where [plan] takes all its
/// rides one after the other. A walk to its first ride is, in the plan, the
/// change to it.
int? _firstLegIn(Itinerary plan, Itinerary journey) {
  final own = ridesOf(plan);
  final at = whereTaken(own, ridesOf(journey));
  if (at == null) return null;
  final first = plan.legs.indexOf(own[at]);
  final walksToIt =
      first > 0 && !journey.legs.first.isRide && !plan.legs[first - 1].isRide;
  return walksToIt ? first - 1 : first;
}
