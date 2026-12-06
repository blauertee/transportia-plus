import '../api/endpoints/stoptimes_endpoint.dart';
import '../api/request_log_line.dart';
import '../api/transitous_api_exception.dart';
import '../models/stop_time.dart';
import '../utils/app_log.dart';

/// The stop itself stays out of the log: its id names it.
const String _kLog = 'StopTimesService';

class StopTimesServiceException implements Exception {
  StopTimesServiceException(this.message);
  final String message;
  @override
  String toString() => 'StopTimesServiceException: $message';
}

class StopTimesService {
  /// Departures asked for per page — enough to fill a screen and scroll a
  /// little past it, so the next page loads on a deliberate scroll.
  static const int defaultPageSize = 25;

  /// Metres around the stop to gather departures from, so a station's
  /// platforms answer as one place rather than one entry each.
  static const double _stopRadiusMetres = 30;

  static Future<StopTimesResponse> fetchStopTimes({
    required String stopId,
    int n = defaultPageSize,
    String? pageCursor,
    DateTime? startTime,
    bool arriveBy = false,
  }) async {
    AppLog.info(
      _kLog,
      'Loading ${arriveBy ? 'arrivals' : 'departures'}: $n'
      '${pageCursor == null ? '' : ', another page'}'
      '${startTime == null ? ', from now' : ', from a set time'}',
    );
    final stopwatch = Stopwatch()..start();
    try {
      final response = await StopTimesEndpoint.stopTimes(
        stopId: stopId,
        n: n,
        radius: _stopRadiusMetres,
        pageCursor: pageCursor,
        time: startTime,
        arriveBy: arriveBy ? true : null,
      );
      AppLog.info(
        _kLog,
        '${response.stopTimes.length} stop time(s) in '
        '${stopwatch.elapsedMilliseconds} ms; '
        'later page ${response.nextPageCursor == null ? 'no' : 'yes'}',
      );
      return response;
    } on TransitousApiException catch (e) {
      AppLog.warning(
        _kLog,
        'Stop times failed: ${loggableServerMessage(e.message)}',
      );
      throw StopTimesServiceException(e.message);
    }
  }
}
