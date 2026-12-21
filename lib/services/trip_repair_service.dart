import '../api/endpoints/trip_endpoint.dart';
import '../api/transitous_api_exception.dart';
import '../models/itinerary.dart';
import '../utils/app_log.dart';
import '../utils/log_caught.dart';
import '../utils/trip_repair.dart';

/// Finds a ride again, so a test can say what the server answers.
typedef RideFinder = Future<Leg?> Function(Leg ride);

const String _kLog = 'TripRepair';

/// Repairs rides whose trip id the server no longer knows; see
/// `utils/trip_repair.dart` for why that happens.
class TripRepairService {
  const TripRepairService._();

  /// Whether [error] is the server saying it has no trip by the id asked
  /// for, rather than not answering.
  static bool isTripGone(Object error) =>
      error is TransitousApiException && error.statusCode == 404;

  /// [ride] as the server knows it now, under its current trip id. Null
  /// when it can't be found again or the server can't be reached.
  static Future<Leg?> findAgain(Leg ride) async {
    if (!canFindAgain(ride)) return null;
    try {
      final answer = await TripEndpoint.refreshItineraryById(
        id: rideIdOf(ride),
      );
      final found = refoundRide(ride, answer);
      AppLog.info(
        _kLog,
        found == null
            ? 'Could not find ${ride.displayName} again'
            : 'Found ${ride.displayName} again under a new trip id',
      );
      return found;
    } catch (e, stackTrace) {
      logCaught(e, stackTrace, name: _kLog, context: 'finding a ride again');
      return null;
    }
  }
}
