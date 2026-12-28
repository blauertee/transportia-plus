import 'dart:math' as math;

import '../models/itinerary.dart';
import 'geo_utils.dart';
import 'journey_graph.dart' show kStopoverMeters;

// Whether a journey is on the same trains as another, by what is planned:
// a delay moves the live times, and a timetable release the trip ids.

/// The rides of [journey], without the ways to, between and from them.
List<Leg> ridesOf(Itinerary journey) => [
  for (final leg in journey.legs)
    if (leg.isRide) leg,
];

/// Where in [own] all of [rides] are taken, one after the other; null when
/// they aren't, and for no rides.
int? whereTaken(List<Leg> own, List<Leg> rides) {
  if (rides.isEmpty) return null;
  for (var at = 0; at + rides.length <= own.length; at++) {
    if (rides.indexed.every((ride) => _carries(own[at + ride.$1], ride.$2))) {
      return at;
    }
  }
  return null;
}

/// Whether a rider on [own] takes [ride]: the same train for all of it, or
/// one timetabled to the same minutes, as a ride the server renumbered is.
bool _carries(Leg own, Leg ride) {
  if (sameDeparture(own, ride) && sameArrival(own, ride)) return true;
  return own.tripId == ride.tripId &&
      !_plannedStart(own).isAfter(_plannedStart(ride)) &&
      !_plannedEnd(own).isBefore(_plannedEnd(ride));
}

/// Whether [own] takes the rides of [journey] but not all of its way: it
/// parts from it before the first or after the last, and never is where
/// [journey] starts or ends. False where it doesn't take the rides at all.
///
/// An ICE and a walk into town are not in a journey by that ICE and a tram,
/// even one going to the same place: that one is there an hour later.
bool leavesOutAnEnd(Itinerary own, Itinerary journey) {
  final ownRides = ridesOf(own);
  final rides = ridesOf(journey);
  final at = whereTaken(ownRides, rides);
  if (at == null) return false;
  final legs = own.legs;
  if (!journey.legs.first.isRide) {
    final before = at == 0 ? null : legs.indexOf(ownRides[at - 1]);
    final way = legs.sublist(
      before == null ? 0 : before + 1,
      legs.indexOf(ownRides[at]) + 1,
    );
    if (!_passes(journey.legs.first.from, [
      if (before != null) legs[before].to,
      for (final leg in way) leg.from,
    ], beyond: before == null ? null : legs.first.from)) {
      return true;
    }
  }
  if (journey.legs.last.isRide) return false;
  final last = at + rides.length - 1;
  final after = last + 1 == ownRides.length
      ? null
      : legs.indexOf(ownRides[last + 1]);
  final way = legs.sublist(legs.indexOf(ownRides[last]), after);
  return !_passes(journey.legs.last.to, [
    for (final leg in way) leg.to,
    if (after != null) legs[after].from,
  ], beyond: after == null ? null : legs.last.to);
}

/// Whether a rider at [places], the ends of a change or of a journey, is at
/// [place] as far as joining journeys goes: a stop is passed through there,
/// a point on the street only within [kStopoverMeters]. Not one nearer to
/// where the journey goes [beyond] them, which it gets to by another ride.
bool _passes(
  TransitPlace place,
  List<TransitPlace> places, {
  required TransitPlace? beyond,
}) {
  double to(TransitPlace other) =>
      coordinateDistanceInMeters(place.lat, place.lon, other.lat, other.lon);
  final nearest = places.map(to).reduce(math.min);
  if (beyond != null && to(beyond) < nearest) return false;
  return place.isStop || nearest <= kStopoverMeters;
}

/// Whether [a] and [b] are one journey from end to end: the same rides,
/// each boarded and left as planned in the other, and a way of its own to
/// the first or from the last in both or in neither. One that stays on its
/// last train, or walks on from it, is another journey.
bool isSameRun(Itinerary a, Itinerary b) {
  final x = ridesOf(a);
  final y = ridesOf(b);
  if (x.isEmpty || x.length != y.length) return false;
  if (a.firstMileLegs.length != b.firstMileLegs.length) return false;
  if (a.lastMileLegs.length != b.lastMileLegs.length) return false;
  return x.indexed.every(
    (ride) =>
        sameDeparture(ride.$2, y[ride.$1]) && sameArrival(ride.$2, y[ride.$1]),
  );
}

bool sameDeparture(Leg a, Leg b) =>
    _plannedStart(a).isAtSameMomentAs(_plannedStart(b));

bool sameArrival(Leg a, Leg b) =>
    _plannedEnd(a).isAtSameMomentAs(_plannedEnd(b));

DateTime _plannedStart(Leg leg) => leg.scheduledStartTime ?? leg.startTime;
DateTime _plannedEnd(Leg leg) => leg.scheduledEndTime ?? leg.endTime;
