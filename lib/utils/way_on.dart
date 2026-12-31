import '../models/itinerary.dart';
import '../models/saved_trip.dart';
import 'one_train.dart' show getOffTogether;
import 'still_works.dart';
import 'trip_plan_relations.dart';
import 'trip_ways.dart';

/// The way that carries on once the journey on screen breaks: of those that
/// still work, the one that is there first.
class WayOn {
  const WayOn._({
    required this.way,
    required this.offLeg,
    required this.boards,
    this.goesOnAfter,
    this.walk,
    this.staysOnTo,
    required this.plan,
    this.isFromFirstStop = false,
    Itinerary? itinerary,
  }) : _itinerary = itinerary;

  final TripWay way;

  /// The leg of the journey on screen it is taken after, by its index; null
  /// from the start.
  final int? offLeg;

  /// The leg of [way] boarded there, by its index; null where it has no ride
  /// any more, and goes on to the end on foot or by the rider's own bike.
  final int? boards;

  /// Where nothing is boarded, the leg of [way] the rider gets off before that;
  /// null from the start.
  final int? goesOnAfter;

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

  /// The journey as it can still be made: see [WorkingWay.itinerary].
  Itinerary get itinerary => _itinerary ?? way.itinerary;
  final Itinerary? _itinerary;
}

/// The way on for the rider on the open journey of [trip]; null while that
/// works, or when nothing gets there any more.
WayOn? wayOnOf(TripWays trip, {required DateTime now}) {
  final open = trip.open!;
  final broken = PlanBreak.ofWay(open, now: now);
  if (broken == null) return null;
  for (final working in waysThatStillWork(trip, now: now)) {
    if (working.isStartBehind || !working.way.endsWith(open)) continue;
    if (broken.settingOff != null) return _leavingFirstStop(working.way);
    final on = _leaving(trip, working, now);
    if (on != null) return on;
  }
  return null;
}

WayOn? _leaving(TripWays trip, WorkingWay working, DateTime now) {
  final open = trip.open!;
  final way = working.way;
  final legs = way.itinerary.legs;
  final parting = partingOf(open, way);
  if (parting != null && canPartAt(open, way, parting, now: now)) {
    final off = open.itinerary.legs[parting.offOpen];
    final getsOffThere = getOffTogether(off, legs[parting.off]);
    return WayOn._(
      way: way,
      offLeg: parting.offOpen,
      boards: parting.at,
      staysOnTo: getsOffThere ? null : parting.off,
      plan: _planBoarding(way, parting.ride),
    );
  }
  final end = ownEndOf(open, way);
  if (end != null && canEndAlone(open, way, end, now: now)) {
    final off = open.itinerary.legs[end.offOpen];
    return WayOn._(
      way: way,
      offLeg: end.offOpen,
      boards: null,
      goesOnAfter: end.off,
      staysOnTo: getOffTogether(off, legs[end.off]) ? null : end.off,
      plan: way.parts.last.plan,
    );
  }
  if (working.isFromStart) {
    final first = legs.indexWhere((leg) => leg.isRide);
    return WayOn._(
      way: way,
      offLeg: null,
      boards: first < 0 ? null : first,
      plan: first < 0 ? way.parts.last.plan : _planBoarding(way, legs[first]),
      itinerary: working.itinerary,
    );
  }
  final place = relatePlans(open.itinerary, way.itinerary).joiningPoints
      .where((point) => isStillBoardable(trip, way, point, now: now))
      .lastOrNull;
  if (place == null) return null;
  if (place.leavesAnyTime) {
    return WayOn._(
      way: way,
      offLeg: place.legIndex,
      boards: null,
      goesOnAfter: place.rideIndex,
      plan: way.parts.last.plan,
    );
  }
  return WayOn._(
    way: way,
    offLeg: place.onArrival
        ? place.legIndex
        : _rideBefore(open.itinerary, place.legIndex),
    boards: place.rideIndex,
    walk: place.walk,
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

/// [way] for a rider at the first stop of the open journey, too late for the
/// ride they were to get there.
WayOn _leavingFirstStop(TripWay way) {
  final ride = way.rides.first;
  return WayOn._(
    way: way,
    offLeg: null,
    boards: way.itinerary.legs.indexOf(ride),
    plan: _planBoarding(way, ride),
    isFromFirstStop: true,
  );
}
