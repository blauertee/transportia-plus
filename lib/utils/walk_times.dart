import '../models/itinerary.dart';
import 'time_utils.dart';

/// Moves the way after a ride with that ride.
///
/// The planner writes a walk's times, and when the ride before it got in, for
/// the moment it was asked. A refresh that asks for the rides alone leaves both
/// behind, and a way it did not find again too: a train nine minutes late would
/// stand beside a walk from when it was to be there.

/// [journey] with every way on foot, by bike or by car after a ride starting as
/// that ride now gets in; [journey] itself where all of them do.
///
/// The way to the first ride stays: whether the rider sets off with it is
/// theirs to say.
Itinerary withWalksAfterRides(Itinerary journey) {
  final legs = walksAfterRides(journey.legs);
  return identical(legs, journey.legs) ? journey : journey.withLegs(legs);
}

/// [withWalksAfterRides] for [legs] of a journey; [legs] itself where nothing
/// moves.
List<Leg> walksAfterRides(List<Leg> legs) {
  final moved = <Leg>[];
  var by = Duration.zero;
  for (final (i, leg) in legs.indexed) {
    final before = i == 0 ? null : legs[i - 1];
    if (before == null || !leg.isStreet) {
      by = Duration.zero;
    } else if (before.isStreet) {
      by = _afterWaiting(by, leg.startTime.difference(before.endTime));
    } else {
      by = _movedWith(before, leg);
    }
    final gotIn = before != null && !before.isStreet ? _gotIn(before) : null;
    moved.add(by == Duration.zero ? leg : leg.movedBy(by, gotIn: gotIn));
  }
  final isMoved = moved.indexed.any((leg) => !identical(leg.$2, legs[leg.$1]));
  return isMoved ? moved : legs;
}

/// [journey] as whoever leaves at [now] makes it, where it has no ride to be in
/// time for and was planned for earlier; else [journey] itself.
Itinerary setOffBy(Itinerary journey, {required DateTime now}) {
  if (journey.legs.any((leg) => leg.isRide)) return journey;
  final late = minuteOf(now).difference(journey.startTime);
  if (late <= Duration.zero) return journey;
  return journey.withLegs([for (final leg in journey.legs) leg.movedBy(late)]);
}

DateTime _gotIn(Leg ride) => ride.to.arrival ?? ride.endTime;

/// How far [walk] has to move to follow [ride]: by as much as that gets in at
/// another time than the walk says it does. A walk that doesn't say so is one
/// of its own, from a place the journey stops at: it only can't start before
/// the rider is there.
Duration _movedWith(Leg ride, Leg walk) {
  // Nobody gets in on it, and its stand-in may have any times.
  if (ride.cancelled) return Duration.zero;
  if (walk.from.arrival case final said?) return _gotIn(ride).difference(said);
  final late = _gotIn(ride).difference(walk.startTime);
  return late.isNegative ? Duration.zero : late;
}

/// What is left of [by] for a way set off on after [wait] at a place.
Duration _afterWaiting(Duration by, Duration wait) {
  if (wait == Duration.zero) return by;
  return by > wait ? by - wait : Duration.zero;
}
