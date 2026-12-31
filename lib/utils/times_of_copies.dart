import '../models/itinerary.dart';
import '../models/saved_trip.dart';
import 'journey_graph.dart' show GraphRide;
import 'one_train.dart';
import 'walk_times.dart' show withWalksAfterRides;

// The live times of one train under several trip ids.
//
// A timetable without live data says a train is on time because it knows no
// better. Where another plan of the trip rides that train by an id that has live
// times, those are how it runs, but only as of when that plan was checked. A
// train that was 11 minutes late an hour ago may have caught up, and a rider
// told so now misses it. So a time is only taken from a check about as new as
// the plan's own, and what is older is left at the timetable's.

/// A journey and when its live times were last asked for; null where nobody
/// knows, as for one that was found by a search and never checked.
typedef Checked = ({Itinerary journey, DateTime? at});

Checked checkedPlan(SavedTrip plan) =>
    (journey: plan.itinerary, at: plan.liveUpdatedAt);

/// How much longer ago than a plan another may have been checked and still say
/// how its trains run. Saved trips checks the plans of a trip every minute, one
/// after the other, so of two the older check is up to a minute and the time of
/// their requests behind.
const Duration kSameRound = Duration(minutes: 2);

bool _isSameRound(DateTime? other, DateTime checkedAt) =>
    other != null && !other.isBefore(checkedAt.subtract(kSameRound));

/// [items] by when each was last checked, the latest first and one never checked
/// last, else in order: of one train under several checks the latest counts.
List<T> latestCheckedFirst<T>(
  Iterable<T> items,
  DateTime? Function(T item) checkedAt,
) {
  final never = DateTime.fromMillisecondsSinceEpoch(0);
  final order = [...items.indexed]
    ..sort((a, b) {
      final by = (checkedAt(b.$2) ?? never).compareTo(checkedAt(a.$2) ?? never);
      return by != 0 ? by : a.$1.compareTo(b.$1);
    });
  return [for (final (_, item) in order) item];
}

/// [journey], checked at [checkedAt], with the live times one of [others] has of
/// a train both take, where it has none itself; the walk after it moves with its
/// arrival. `since` is when the oldest of them was asked for, null where none
/// were taken.
///
/// The latest check of the same round that has any counts ([kSameRound]). Only
/// times are taken, and only for a stretch the other rides whole: whether the
/// train runs each timetable says for itself, and nobody reported the stops it
/// leaves out.
({Itinerary journey, DateTime? since}) withTimesOfCopies(
  Itinerary journey, {
  required DateTime checkedAt,
  required Iterable<Checked> others,
}) {
  final sorted = latestCheckedFirst(others, (other) => other.at);
  final [own, ...known] = withOneIdPerTrain([
    journey,
    for (final other in sorted) other.journey,
  ]);
  final live = [
    for (final (i, other) in known.indexed)
      if (_isSameRound(sorted[i].at, checkedAt))
        for (final ride in other.legs)
          if (ride.isRide && ride.realTime && !isOff(ride))
            (ride: ride, at: sorted[i].at!),
  ];
  DateTime? since;
  final legs = [...journey.legs];
  for (final (i, leg) in own.legs.indexed) {
    if (!_isSilent(leg)) continue;
    for (final (:ride, :at) in live) {
      final same = _asCopyOf(leg, ride);
      if (same == null) continue;
      legs[i] = legs[i].withTimesOfCopy(same);
      if (since == null || at.isBefore(since)) since = at;
      break;
    }
  }
  return since == null
      ? (journey: journey, since: null)
      : (journey: withWalksAfterRides(journey.withLegs(legs)), since: since);
}

/// The plans among [others] to check along with [journey], itself checked at
/// [checkedAt]: those that may have live times of a train it has none of. One
/// for each other id of that train, and none that was checked in the same round.
List<SavedTrip> plansToAsk(
  Itinerary journey,
  Iterable<SavedTrip> others, {
  required DateTime checkedAt,
}) {
  final sorted = latestCheckedFirst(others, (plan) => plan.liveUpdatedAt);
  final [own, ...known] = withOneIdPerTrain([
    journey,
    for (final plan in sorted) plan.itinerary,
  ]);
  final asked = <String>{};
  final plans = <SavedTrip>{};
  for (final leg in own.legs.where(_isSilent)) {
    for (final (i, other) in known.indexed) {
      for (final ride in other.legs) {
        if (_asCopyOf(leg, ride) == null || !asked.add(ride.tripId!)) continue;
        // The latest check of this id: an older one would say no more.
        if (!_isSameRound(sorted[i].liveUpdatedAt, checkedAt)) {
          plans.add(sorted[i]);
        }
      }
    }
  }
  return plans.toList();
}

/// Whether [leg] is a ride that runs, as far as its timetable knows, which has no
/// live times of it.
bool _isSilent(Leg leg) => leg.isRide && !leg.realTime && !isOff(leg);

/// The stretch [leg] rides of its train as [ride] has it under another trip id;
/// null where that is another train, or not on it all the way.
Leg? _asCopyOf(Leg leg, Leg ride) =>
    ride.isRide &&
        ride.tripId != leg.tripId &&
        GraphRide.trainOf(ride) == GraphRide.trainOf(leg)
    ? cutTo(ride, leg.from, leg.to)
    : null;
