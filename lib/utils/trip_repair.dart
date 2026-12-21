import '../models/itinerary.dart';
import '../models/transitous/itinerary_id.dart';

// How a ride is found again once the server no longer knows its trip id.
//
// A MOTIS trip id ends on the number the timetable feed gives the trip, and
// some feeds (DELFI, which carries most of Germany) number every trip afresh
// with each release. Once the server loads a new one, every id handed out
// before it is gone, and `/trip` answers 404, while the train itself still
// runs. Asked for the ride by its name, stations and planned times
// (`/refresh-itinerary` with a structured id), the server finds it again
// under its new id.

/// [ride] asked of `/refresh-itinerary` as a journey of its own, so the
/// server finds it again by its name, stations and planned times.
///
/// The server takes a leg as a ride only while it carries a trip id, so the
/// stale one goes along; it does not have to be one the server still knows.
ItineraryId rideIdOf(Leg ride) => ItineraryId(legs: [LegId.fromLeg(ride)]);

/// Whether [ride] can be asked for again by [rideIdOf]: the server matches
/// a ride by its name, and a nameless one would match nothing.
bool canFindAgain(Leg ride) =>
    ride.isRide && (ride.displayName?.isNotEmpty ?? false);

/// Whether [fresh] is the ride [planned] under another trip id: the same
/// name, leaving at the same planned time.
///
/// The planned departure, not the live one: a delay moves the live time,
/// and a line every ten minutes has another ride by the same name at the
/// next one.
bool isRenumberedRide(Leg planned, Leg fresh) {
  if (!canFindAgain(planned) || !fresh.isRide) return false;
  if (planned.tripId == fresh.tripId) return false;
  if (planned.displayName != fresh.displayName) return false;
  return _plannedDeparture(planned).isAtSameMomentAs(_plannedDeparture(fresh));
}

/// The ride in [answer] that is [planned] renumbered, or null when the
/// server could not find it: it then sends a cancelled stand-in without a
/// trip id.
Leg? refoundRide(Leg planned, Itinerary answer) =>
    answer.legs.where((leg) => isRenumberedRide(planned, leg)).firstOrNull;

/// Each ride of [planned] that [fresh] has under another trip id, old id to
/// new. [fresh] must be [planned] refreshed: rides are paired in order.
Map<String, String> renumberedRides(List<Leg> planned, List<Leg> fresh) => {
  for (final (i, leg) in planned.indexed)
    if (i < fresh.length && isRenumberedRide(leg, fresh[i]))
      leg.tripId!: fresh[i].tripId!,
};

DateTime _plannedDeparture(Leg leg) => leg.scheduledStartTime ?? leg.startTime;
