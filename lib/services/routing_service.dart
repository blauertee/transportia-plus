import '../api/endpoints/plan_endpoint.dart';
import '../api/transitous_api_exception.dart';
import '../models/itinerary.dart';
import '../models/itinerary_response.dart';
import '../models/planner_place.dart';
import '../models/routing_options.dart';
import '../models/time_selection.dart';
import 'rental_providers_service.dart';
import 'routing_options_service.dart';
import '../utils/app_log.dart';

const String _kLog = 'RoutingService';

class RoutingService {
  static Future<List<Itinerary>> findRoutes({
    required PlannerPlace from,
    required PlannerPlace to,
    TimeSelection? timeSelection,
    RoutingOptions? options,
  }) async {
    final response = await findRoutesPaginated(
      from: from,
      to: to,
      timeSelection: timeSelection,
      options: options,
    );
    return response.itineraries;
  }

  /// [options] are the ones configured for this search. Falling back to the
  /// stored defaults is for journeys nobody configured — a deep link, or a
  /// second opinion on an itinerary opened from history.
  ///
  /// A [from] or [to] that is a stop is searched by its id, so the results
  /// board there, or walk to a better stop nearby, rather than walking in
  /// from its coordinate first.
  ///
  /// [streetLegFloor] makes it the wider search: see
  /// [RoutingOptions.toPlanParams].
  static Future<ItineraryResponse> findRoutesPaginated({
    required PlannerPlace from,
    required PlannerPlace to,
    TimeSelection? timeSelection,
    String? pageCursor,
    RoutingOptions? options,
    Duration? streetLegFloor,
  }) async {
    final resolved = options ?? await RoutingOptionsService.load();
    final providerGroups = await RentalProvidersService.activeGroupIds();

    final params = resolved.toPlanParams(
      fromPlace: from.query,
      toPlace: to.query,
      pageCursor: pageCursor,
      rentalProviderGroups: providerGroups,
      time: timeSelection == null || timeSelection.isNow
          ? null
          : timeSelection.dateTime,
      arriveBy: timeSelection != null && !timeSelection.isNow
          ? timeSelection.isArriveBy
          : null,
      streetLegFloor: streetLegFloor,
    );

    AppLog.info(
      _kLog,
      [
        'Route search: ${_timeLogLine(timeSelection)}',
        if (pageCursor != null) 'another page',
        if (from is PlannerStop) 'from a stop',
        if (to is PlannerStop) 'to a stop',
        if (streetLegFloor != null)
          'wider search (${streetLegFloor.inMinutes} min)',
      ].join(', '),
    );
    AppLog.debug(
      _kLog,
      'Options: ${resolved.logSummary}; '
      '${providerGroups.length} rental provider group(s)',
    );
    final stopwatch = Stopwatch()..start();
    try {
      final response = await PlanEndpoint.plan(params);
      AppLog.info(
        _kLog,
        '${response.itineraries.length} itinerary(ies) in '
        '${stopwatch.elapsedMilliseconds} ms; '
        'earlier page ${response.previousPageCursor == null ? 'no' : 'yes'}, '
        'later page ${response.nextPageCursor == null ? 'no' : 'yes'}',
      );
      return response;
    } on TransitousApiException catch (e, stackTrace) {
      AppLog.warning(
        _kLog,
        'Failed to load routes',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// When the search is for, without the time itself.
  static String _timeLogLine(TimeSelection? time) {
    if (time == null || time.isNow) return 'leaving now';
    return time.isArriveBy ? 'arriving by a set time' : 'leaving at a set time';
  }
}
