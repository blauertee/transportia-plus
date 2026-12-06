import '../api/endpoints/trip_endpoint.dart';
import '../models/itinerary.dart';
import '../utils/app_log.dart';

class TripDetailsService {
  static Future<Itinerary> fetchTripDetails({required String tripId}) async {
    AppLog.info('TripDetailsService', 'Loading trip $tripId');
    final trip = await TripEndpoint.trip(tripId: tripId);
    AppLog.debug('TripDetailsService', 'Trip has ${trip.legs.length} leg(s)');
    return trip;
  }
}
