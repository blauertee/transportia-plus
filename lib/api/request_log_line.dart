import 'package:http/http.dart' as http;

/// Query parameters whose values say how the app searched, never where:
/// modes, limits, switches, ids of trips and rental providers. Every other
/// parameter is logged by name alone, so a place, a search text, a stop or
/// a coordinate never reaches the log.
const Set<String> _kLoggableValues = {
  'additionalTransferTime',
  'algorithm',
  'arriveBy',
  'cyclingSpeed',
  'detailedLegs',
  'detailedTransfers',
  'direction',
  'directMode',
  'directModes',
  'elevationCosts',
  'exactRadius',
  'fastestDirectFactor',
  'fastestSlowDirectFactor',
  'fetchStops',
  'grouped',
  'joinInterlinedLegs',
  'language',
  'luggage',
  'maxDirectTime',
  'maxItineraries',
  'maxMatchingDistance',
  'maxPostTransitTime',
  'maxPreTransitTime',
  'maxTransfers',
  'maxTravelTime',
  'minTransferTime',
  'mode',
  'modes',
  'n',
  'noCompulsoryReservation',
  'numItineraries',
  'numLegAlternatives',
  'numResults',
  'passengers',
  'pedestrianProfile',
  'pedestrianSpeed',
  'postTransitModes',
  'precision',
  'preTransitModes',
  'providerGroups',
  'providers',
  'radius',
  'realtimeMode',
  'requireBikeTransport',
  'requireCarTransport',
  'requireDisplayNameMatch',
  'routeIdx',
  'searchWindow',
  'slowDirect',
  'timeout',
  'timetableView',
  'transferTimeFactor',
  'transitModes',
  'tripId',
  'type',
  'useRoutedTransfers',
  'viaMinimumStay',
  'window',
  'withAlerts',
  'withDistance',
  'withFares',
  'withProviders',
  'withScheduledSkippedStops',
  'withStations',
  'withVehicles',
  'withZones',
  'zoom',
};

/// Past this, a value is cut: a long provider list says no more for being
/// whole, and a log line should fit on a screen.
const int _kMaxValueLength = 60;

/// [query] as a log line safe to share: `arriveBy=true n=25 fromPlace
/// toPlace`. Values only for the parameters in [_kLoggableValues]; the rest
/// by name, so the line still shows what was asked without saying where.
/// Unset parameters are left out, as the request leaves them out.
String loggableQuery(Map<String, String?> query) {
  final parts = <String>[];
  for (final MapEntry(:key, :value) in query.entries) {
    if (value == null) continue;
    if (!_kLoggableValues.contains(key)) {
      parts.add(key);
      continue;
    }
    final shown = value.length > _kMaxValueLength
        ? '${value.substring(0, _kMaxValueLength)}…'
        : value;
    parts.add('$key=$shown');
  }
  return parts.join(' ');
}

/// A latitude and longitude as MOTIS writes them back in an error:
/// `52.520000,13.405000`, `52.52, 13.405`.
final RegExp _kCoordinatePair = RegExp(r'-?\d{1,3}\.\d+\s*,\s*-?\d{1,3}\.\d+');

/// [message] from the server with any coordinates in it blanked: MOTIS can
/// quote back the place it could not use.
String loggableServerMessage(String message) =>
    message.replaceAll(_kCoordinatePair, '<coordinates>');

/// What a failed request threw, without the request's URL: `package:http`
/// puts the full URL, query and all, into a [http.ClientException]'s text.
String loggableTransportError(Object error) => switch (error) {
  http.ClientException(:final message) => 'ClientException: $message',
  _ => error.toString(),
};
