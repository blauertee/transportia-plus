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
    : isWhole = plan.isWholly(id),
      firstLeg = _firstLegIn(plan.itinerary, journey);

  /// How [journey], which would be saved under [id], is among [saved]; null
  /// when it is not, or cannot be (an [id] of null).
  ///
  /// A plan it is wholly saved as goes before one it is a part of. A plan
  /// branching off another names that one's parts as its own too, so among
  /// those, one that really rides the journey goes first.
  static SavedJourney? find(
    Iterable<SavedTrip> saved,
    String? id,
    Itinerary journey,
  ) {
    if (id == null) return null;
    final covering = [
      for (final plan in saved)
        if (plan.covers(id)) plan,
    ];
    if (covering.isEmpty) return null;
    final plan =
        covering.where((plan) => plan.id == id).firstOrNull ??
        covering.where((plan) => plan.isWholly(id)).firstOrNull ??
        covering
            .where((plan) => _firstLegIn(plan.itinerary, journey) != null)
            .firstOrNull ??
        covering.first;
    return SavedJourney._(saved, plan, id, journey);
  }

  final Iterable<SavedTrip> _saved;

  final SavedTrip plan;

  /// The journey is [plan] itself, not only a part of it.
  final bool isWhole;

  /// The leg of [plan] the journey starts with; null when [plan] does not
  /// take its rides.
  final int? firstLeg;

  /// The trip [plan] is one of, with all its plans.
  late final TripGroup group = TripGroup.fromTrips(
    _saved,
  ).firstWhere((group) => group.id == plan.group);
}

/// The leg of [plan] that [journey] starts with, where [plan] takes all its
/// rides one after the other. A walk to its first ride is, in the plan, the
/// change to it.
int? _firstLegIn(Itinerary plan, Itinerary journey) {
  final own = [
    for (final (i, leg) in plan.legs.indexed)
      if (leg.isRide) (i, leg),
  ];
  final rides = [
    for (final leg in journey.legs)
      if (leg.isRide) leg,
  ];
  if (rides.isEmpty) return null;
  for (var at = 0; at + rides.length <= own.length; at++) {
    final takesThem = rides.indexed.every(
      (ride) => _carries(own[at + ride.$1].$2, ride.$2),
    );
    if (!takesThem) continue;
    final (first, _) = own[at];
    final walksToIt =
        first > 0 && !journey.legs.first.isRide && !plan.legs[first - 1].isRide;
    return walksToIt ? first - 1 : first;
  }
  return null;
}

/// Whether a rider on [own] takes [ride]: the same train for all of it, or
/// one timetabled to the same minutes, as a ride the server renumbered is.
bool _carries(Leg own, Leg ride) {
  final leaves = _plannedStart(own).compareTo(_plannedStart(ride));
  final arrives = _plannedEnd(own).compareTo(_plannedEnd(ride));
  if (leaves == 0 && arrives == 0) return true;
  return own.tripId == ride.tripId && leaves <= 0 && arrives >= 0;
}

DateTime _plannedStart(Leg leg) => leg.scheduledStartTime ?? leg.startTime;
DateTime _plannedEnd(Leg leg) => leg.scheduledEndTime ?? leg.endTime;
