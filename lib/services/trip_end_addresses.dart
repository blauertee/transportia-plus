import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;

import '../models/saved_trip.dart';
import '../utils/log_caught.dart';
import 'transitous_geocode_service.dart';

/// [trip] with the nearest address for each end that has no name but its
/// coordinates. An end nothing is found for keeps them, as does one whose
/// answer takes longer than [patience].
Future<SavedTrip> withEndAddresses(SavedTrip trip, {Duration? patience}) async {
  final (from, to) = await (
    trip.startIsNameless
        ? _addressAt(trip.fromLat, trip.fromLon, patience)
        : _none,
    trip.endIsNameless ? _addressAt(trip.toLat, trip.toLon, patience) : _none,
  ).wait;
  return trip.withEndNames(from: from, to: to);
}

Future<String?> get _none async => null;

Future<String?> _addressAt(double lat, double lon, Duration? patience) async {
  try {
    final answer = TransitousGeocodeService.reverseGeocode(
      place: LatLng(lat, lon),
    );
    final found = await (patience == null ? answer : answer.timeout(patience));
    return found?.name;
  } catch (e, stackTrace) {
    logCaught(
      e,
      stackTrace,
      name: 'TripEndAddresses',
      context: 'address of a trip end',
    );
    return null;
  }
}
