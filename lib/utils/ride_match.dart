import '../models/itinerary.dart';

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
