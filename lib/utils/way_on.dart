import '../models/itinerary.dart';
import '../models/saved_trip.dart';
import 'journey_graph.dart' show GraphRide;
import 'still_works.dart';
import 'trip_plan_relations.dart';
import 'trip_ways.dart';
import 'walk_target.dart';

/// The way that carries on once the journey on screen breaks: of those that
/// still work, the one that is there first.
class WayOn {
  const WayOn._({
    required this.way,
    required this.offLeg,
    required this.boards,
    required this.walk,
    required this.staysOnTo,
    required this.plan,
    this.isFromFirstStop = false,
  });

  final TripWay way;

  /// The leg of the journey on screen it is taken after, by its index; null
  /// from the start.
  final int? offLeg;

  /// The leg of [way] boarded there, by its index.
  final int boards;

  /// The way on foot to that, where [way] itself gets to the place by another
  /// train and so has none to it; null else.
  final Duration? walk;

  /// The leg of [way] the rider stays on past where the journey on screen
  /// leaves that train, or gets off before; null else.
  final int? staysOnTo;

  /// The plan the rider goes on with from there; [way] may take another
  /// later on. Null for one without a plan.
  final SavedTrip? plan;

  /// It is taken where the first ride of the journey on screen was to be, by a
  /// rider who set off and won't be there in time for that.
  final bool isFromFirstStop;

  Itinerary get itinerary => way.itinerary;
}

/// The way on for the rider on the open journey of [trip]; null while that
/// works, or when nothing gets there any more.
///
/// One leaving from a place the clock is past, on a train that did run, is no
/// way on for whoever took that.
WayOn? wayOnOf(TripWays trip, {required DateTime now}) {
  final open = trip.open!;
  final broken = PlanBreak.of(open.itinerary);
  if (broken == null) return null;
  for (final working in waysThatStillWork(trip, now: now)) {
    if (!working.way.endsWith(open)) continue;
    final on = _leaving(trip, working, now);
    if (on == null || _isPassed(open.itinerary, on.offLeg, broken, now)) {
      continue;
    }
    return on;
  }
  return null;
}

WayOn? _leaving(TripWays trip, WorkingWay working, DateTime now) {
  final open = trip.open!;
  final way = working.way;
  final legs = way.itinerary.legs;
  final broken = PlanBreak.of(open.itinerary)!;
  final parting = partingOf(open, way);
  if (parting != null && parting.offOpen * 2 + 1 <= broken.along) {
    final off = open.itinerary.legs[parting.offOpen];
    final getsOffThere = isSameStop(off.to, legs[parting.off].to);
    return WayOn._(
      way: way,
      offLeg: parting.offOpen,
      boards: parting.at,
      walk: null,
      staysOnTo: getsOffThere ? null : parting.off,
      plan: _planBoarding(way, parting.ride),
    );
  }
  if (working.isFromStart) {
    final first = legs.indexWhere((leg) => leg.isRide);
    return WayOn._(
      way: way,
      offLeg: null,
      boards: first,
      walk: null,
      staysOnTo: null,
      plan: _planBoarding(way, legs[first]),
    );
  }
  final place = relatePlans(open.itinerary, way.itinerary).joiningPoints
      .where((point) => isStillBoardable(trip, way, point, now: now))
      .lastOrNull;
  if (place == null) return null;
  return WayOn._(
    way: way,
    offLeg: place.onArrival
        ? place.legIndex
        : _rideBefore(open.itinerary, place.legIndex),
    boards: place.rideIndex,
    walk: place.walk,
    staysOnTo: null,
    plan: _planBoarding(way, place.ride),
  );
}

int? _rideBefore(Itinerary journey, int leg) {
  final at = journey.legs.lastIndexWhere((leg) => leg.isRide, leg - 1);
  return leg == 0 || at < 0 ? null : at;
}

/// The plan [way] takes [ride] from.
SavedTrip? _planBoarding(TripWay way, Leg ride) => way.parts
    .where((part) => part.rides.any((own) => isBoardedAs(own, ride)))
    .lastOrNull
    ?.plan;

/// Whether the clock is past the place after [offLeg] of [journey], on a ride
/// from there, on this side of where it is [broken], that runs.
bool _isPassed(
  Itinerary journey,
  int? offLeg,
  PlanBreak broken,
  DateTime now,
) => journey.legs
    .take(broken.along ~/ 2 + 1)
    .skip(offLeg == null ? 0 : offLeg + 1)
    .any((leg) => leg.isRide && !leg.cancelled && !leg.startTime.isAfter(now));

/// The way on for a rider who set off on the open journey of [trip] and gets to
/// its first stop at [thereAt], too late for the ride: of the ways boarding
/// something else there, the one that is there first. Null when none does.
WayOn? wayOnFromFirstStop(
  TripWays trip, {
  required DateTime thereAt,
  required DateTime now,
}) {
  final open = trip.open!;
  TripWay? soonest;
  for (final way in trip.all) {
    if (!way.endsWith(open)) continue;
    if (!isBoardableAtFirstStop(trip, way, thereAt: thereAt, now: now)) {
      continue;
    }
    final arrives = way.itinerary.endTime;
    // The first of those in together: a saved one.
    if (soonest == null || arrives.isBefore(soonest.itinerary.endTime)) {
      soonest = way;
    }
  }
  if (soonest == null) return null;
  final ride = soonest.rides.first;
  return WayOn._(
    way: soonest,
    offLeg: null,
    boards: soonest.itinerary.legs.indexOf(ride),
    walk: null,
    staysOnTo: null,
    plan: _planBoarding(soonest, ride),
    isFromFirstStop: true,
  );
}

/// Whether a rider at the first stop of [trip]'s open journey from [thereAt] on
/// gets on [way]'s first ride there, another than theirs, and through from it.
bool isBoardableAtFirstStop(
  TripWays trip,
  TripWay way, {
  required DateTime thereAt,
  required DateTime now,
}) {
  final (missed, ride) = (trip.open!.rides.firstOrNull, way.rides.firstOrNull);
  if (missed == null || ride == null) return false;
  if (GraphRide.trainOf(missed) == GraphRide.trainOf(ride)) return false;
  if (WalkTarget.between(missed.from, ride.from) is AnotherStation) {
    return false;
  }
  final leaves = ride.from.departure ?? ride.startTime;
  return leaves.isAfter(now) &&
      !leaves.isBefore(thereAt) &&
      PlanBreak.of(way.itinerary) == null;
}
