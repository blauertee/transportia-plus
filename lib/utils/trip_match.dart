import '../models/itinerary.dart';
import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import 'geo_utils.dart';

/// Ends of two journeys this close count as the same place.
const double kSameEndMeters = 1000;

/// Departures this close on the same day can be options for one journey.
const Duration kSameJourneyWindow = Duration(hours: 3);

/// Modes whose shared ride makes two journeys one: a long-distance train
/// both take is the journey, whatever the way to it. A shared S-Bahn alone
/// is not.
const Set<String> kLongDistanceModes = {
  'HIGHSPEED_RAIL',
  'LONG_DISTANCE',
  'NIGHT_RAIL',
  'COACH',
};

/// Whether [candidate] looks like another plan for the trip [plan] belongs
/// to: the same direction, and either both ends within [kSameEndMeters]
/// with departures within [kSameJourneyWindow] on the same day, or a shared
/// long-distance ride. Return trips never match: their ends are swapped.
bool looksLikeSameJourney(SavedTrip candidate, SavedTrip plan) {
  final sameEnds =
      _near(candidate.fromLat, candidate.fromLon, plan.fromLat, plan.fromLon) &&
      _near(candidate.toLat, candidate.toLon, plan.toLat, plan.toLon);
  if (sameEnds) {
    final a = candidate.departureTime.toLocal();
    final b = plan.departureTime.toLocal();
    final sameDay = a.year == b.year && a.month == b.month && a.day == b.day;
    if (sameDay && a.difference(b).abs() <= kSameJourneyWindow) return true;
  }
  return _sharesLongDistanceRide(candidate.itinerary, plan.itinerary);
}

/// The upcoming trips [candidate] could be another plan of, soonest first.
List<TripGroup> matchingTrips(
  SavedTrip candidate,
  List<TripGroup> groups, {
  required DateTime now,
}) => [
  for (final group in groups)
    if (!group.isPastAt(now) &&
        !group.plans.any((plan) => plan.id == candidate.id) &&
        group.plans.any((plan) => looksLikeSameJourney(candidate, plan)))
      group,
];

bool _near(double lat1, double lon1, double lat2, double lon2) =>
    coordinateDistanceInMeters(lat1, lon1, lat2, lon2) <= kSameEndMeters;

bool _sharesLongDistanceRide(Itinerary a, Itinerary b) {
  final rides = {
    for (final leg in a.legs)
      if (leg.isRide && kLongDistanceModes.contains(leg.mode)) leg.tripId,
  };
  return b.legs.any(
    (leg) =>
        leg.isRide &&
        kLongDistanceModes.contains(leg.mode) &&
        rides.contains(leg.tripId),
  );
}
