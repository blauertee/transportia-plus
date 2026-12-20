import '../api/endpoints/trip_endpoint.dart';
import '../models/itinerary.dart';
import '../utils/app_log.dart';
import 'trip_repair_service.dart';

class TripDetailsService {
  /// The whole run of the trip [tripId].
  ///
  /// With the [ride] it came from, a trip the server no longer knows by
  /// that id (its timetable renumbered since) is found again and loaded
  /// under its new one.
  static Future<Itinerary> fetchTripDetails({
    required String tripId,
    Leg? ride,
    RideFinder findAgain = TripRepairService.findAgain,
  }) async {
    AppLog.info('TripDetailsService', 'Loading trip $tripId');
    final Itinerary trip;
    try {
      trip = await TripEndpoint.trip(tripId: tripId);
    } catch (e) {
      if (ride == null || !TripRepairService.isTripGone(e)) rethrow;
      final renumbered = (await findAgain(ride))?.tripId;
      if (renumbered == null || renumbered == tripId) rethrow;
      AppLog.info('TripDetailsService', 'Loading it as $renumbered');
      return TripEndpoint.trip(tripId: renumbered);
    }
    AppLog.debug('TripDetailsService', 'Trip has ${trip.legs.length} leg(s)');
    return trip;
  }
}
