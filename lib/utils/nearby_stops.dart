import 'dart:math' as math;

import 'package:maplibre_gl/maplibre_gl.dart';

import '../models/stop_time.dart';
import '../services/transitous_map_service.dart';
import 'geo_utils.dart';
import 'time_utils.dart';

/// Metres each way from the rider that stops are looked for, which is as far
/// as most people will walk to a departure they can see on a list.
const double kNearbyStopsRadiusMetres = 500;

/// The most stops listed; each one is a request for its departures.
const int kNearbyStopsLimit = 5;

/// A box [kNearbyStopsRadiusMetres] each way around [center].
LatLngBounds nearbyStopsBounds(LatLng center) {
  const metresPerDegreeOfLatitude = 111320.0;
  final latitudeDelta = kNearbyStopsRadiusMetres / metresPerDegreeOfLatitude;
  // A degree of longitude shrinks towards the poles; the clamp keeps the box
  // finite there.
  final longitudeDelta =
      latitudeDelta /
      math.cos(center.latitude * math.pi / 180).clamp(0.01, 1.0);
  return LatLngBounds(
    southwest: LatLng(
      center.latitude - latitudeDelta,
      center.longitude - longitudeDelta,
    ),
    northeast: LatLng(
      center.latitude + latitudeDelta,
      center.longitude + longitudeDelta,
    ),
  );
}

/// The [limit] stops with an id closest to [center], nearest first.
///
/// A stop without an id cannot be asked for its departures, so it is no use
/// here however close it is.
List<MapStop> nearestStops(
  List<MapStop> stops,
  LatLng center, {
  int limit = kNearbyStopsLimit,
}) {
  double distance(MapStop stop) => coordinateDistanceInMeters(
    center.latitude,
    center.longitude,
    stop.lat,
    stop.lon,
  );
  final withIds = [
    for (final stop in stops)
      if (stop.stopId != null && stop.stopId!.isNotEmpty) stop,
  ]..sort((a, b) => distance(a).compareTo(distance(b)));
  return withIds.take(limit).toList();
}

/// When [stopTime] leaves, or arrives where it does not leave again.
DateTime? departureKey(StopTime stopTime) {
  final place = stopTime.place;
  return place.departure ??
      place.scheduledDeparture ??
      place.arrival ??
      place.scheduledArrival;
}

/// When the departure at [index] leaves, where it is the first of
/// [departures] on its day: a list names each day once, over its first
/// departure. Null for the others. The day is that of the stop.
///
/// [headedBy] is a time on the day the list's own heading already says, so
/// the first departure only names its day where that is another one.
PlaceTime? dayStartedBy(
  List<StopTime> departures,
  int index, {
  DateTime? headedBy,
}) {
  final leaves = departureKey(departures[index]);
  if (leaves == null) return null;
  final tz = departures[index].place.tz;
  final time = (at: leaves, tz: tz);
  // Past any without a time, which is on no day and starts none.
  final before =
      departures.take(index).map(departureKey).nonNulls.lastOrNull ?? headedBy;
  final startsOne = startsDay(
    time,
    before: before == null ? null : (at: before, tz: tz),
  );
  return startsOne ? time : null;
}

/// What the stops would show, as one string per stop: its name and the trips
/// and times it would list.
///
/// A backend may split one physical stop into several ids — platforms,
/// directions, or plain duplicates — that all serve the same departures. Two
/// stops with the same name and the same trips at the same times are that one
/// stop, and it should be listed once.
String departuresSignature(String stopName, List<StopTime> departures) {
  final trips = departures
      .map((d) => '${d.tripId}@${departureKey(d)?.toIso8601String()}')
      .join('|');
  return '${stopName.trim().toLowerCase()}::$trips';
}

/// The lines that call in [departures], each once, soonest first: what the
/// nearby list says under a stop ("S3, S5, U2").
List<String> lineNames(List<StopTime> departures) => {
  for (final departure in departures)
    if ((departure.displayName.isNotEmpty
            ? departure.displayName
            : departure.routeShortName)
        case final name when name.isNotEmpty)
      name,
}.toList();
