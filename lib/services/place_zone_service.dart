import '../api/endpoints/stoptimes_endpoint.dart';
import '../models/my_location.dart';
import '../models/routing_params.dart';
import '../models/stop_time.dart';
import '../utils/app_log.dart';
import '../utils/geo_utils.dart';
import '../utils/log_caught.dart';
import 'favorites_service.dart';
import 'saved_places_service.dart';
import 'transitous_geocode_service.dart';

/// Never the place itself, nor its zone.
const String _kLog = 'PlaceZone';

/// Finds the time zone of a place picked for a search that came without one: a
/// recent from before it was stored, a point on the map, a link, or one the
/// geocoder names none for, as in New York.
///
/// What leaves near a place says its zone, so that is what is asked for.
class PlaceZoneService {
  const PlaceZoneService._();

  /// How far around a place to look for a stop, in metres: each only where the
  /// one before has nothing. In a city the last would answer with hundreds of
  /// stops, and the first is enough.
  static const List<double> _radii = [300, 1500, 5000];

  /// How long a search waits for a zone it needs. An answer takes a fifth of a
  /// second; without one the time is by the phone's clock.
  static const Duration _searchWait = Duration(seconds: 2);

  /// What was asked for, by place, so that each is asked for once.
  static final Map<String, Future<String?>> _asked = {};

  /// For tests, which share it.
  static void forgetAsked() => _asked.clear();

  /// Whether the zone of [place] is to be found. My Location has none: a time
  /// there is the phone's.
  static bool isUnknown(TransitousLocationSuggestion? place) =>
      place != null && place.tz == null && !place.isMyLocation;

  /// The zone [place] is in, known or asked for, and then kept with the recents
  /// and favourites there. Null where nothing leaves near it, or when the
  /// server can't be reached: only then is it asked for again another time.
  static Future<String?> zoneOf(TransitousLocationSuggestion place) async {
    if (!isUnknown(place)) return place.tz;
    final key = place.stopId ?? coordKey(place.lat, place.lon);
    final tz = await (_asked[key] ??= _ask(place, key));
    if (tz != null) await remember(place, tz);
    return tz;
  }

  /// Gives the recents and favourites at [place] the zone [tz], where they have
  /// none.
  static Future<void> remember(
    TransitousLocationSuggestion place,
    String tz,
  ) async {
    await SavedPlacesService.recordZone(place.lat, place.lon, tz);
    await FavoritesService.recordZone(place.lat, place.lon, tz);
  }

  /// [params] as they are to be searched: the time counts at a place whose zone
  /// may still be on its way, which is waited for, briefly.
  static Future<RoutingParams> settled(RoutingParams params) async {
    final place = params.time.isArriveBy ? params.to : params.from;
    if (params.time.isNow || place == null || !isUnknown(place)) return params;
    final tz = await soon(place);
    return tz == null ? params : params.withZone(place, tz);
  }

  /// [zoneOf], or null when that takes longer than a search waits.
  static Future<String?> soon(TransitousLocationSuggestion place) =>
      zoneOf(place).timeout(_searchWait, onTimeout: () => null);

  static Future<String?> _ask(
    TransitousLocationSuggestion place,
    String key,
  ) async {
    try {
      final tz = await _find(place);
      AppLog.debug(_kLog, tz == null ? 'Nothing says it' : 'Found');
      return tz;
    } catch (e, stackTrace) {
      logCaught(e, stackTrace, name: _kLog, context: 'finding a zone');
      _asked.remove(key)?.ignore();
      return null;
    }
  }

  static Future<String?> _find(TransitousLocationSuggestion place) async {
    if (place.stopId case final stopId?) {
      final response = await StopTimesEndpoint.stopTimes(stopId: stopId, n: 1);
      if (_nearest(response, place) case final tz?) return tz;
    }
    for (final radius in _radii) {
      final response = await StopTimesEndpoint.stopTimes(
        centerLat: place.lat,
        centerLon: place.lon,
        radius: radius,
        n: 1,
      );
      if (_nearest(response, place) case final tz?) return tz;
    }
    return null;
  }

  /// The zone of the stop nearest to [place]: near a border they can differ.
  static String? _nearest(
    StopTimesResponse response,
    TransitousLocationSuggestion place,
  ) {
    double away(StopTime it) => coordinateDistanceInMeters(
      place.lat,
      place.lon,
      it.place.lat,
      it.place.lon,
    );
    final zoned = [
      for (final it in response.stopTimes)
        if (it.place.tz != null) it,
    ]..sort((a, b) => away(a).compareTo(away(b)));
    return zoned.firstOrNull?.place.tz;
  }
}
