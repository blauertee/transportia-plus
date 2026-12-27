import 'dart:convert';

/// Builds `/plan` itinerary JSON in the shape the planner actually returns.
///
/// This matters more than it looks. Transitous wraps a journey between two
/// coordinates in walk legs whose outer endpoints are named with the
/// literal placeholders `START` and `END`:
///
/// ```
/// WALK           START                   -> S+U Berlin Hauptbahnhof
/// REGIONAL_RAIL  S+U Berlin Hauptbahnhof -> Flughafen BER
/// WALK           Flughafen BER           -> END
/// ```
///
/// Tests that use a single tidy transit leg never see those placeholders,
/// and so cannot catch code that reads the outermost names directly.
Map<String, dynamic> planItineraryJson({
  required DateTime departure,
  String fromStop = 'S+U Berlin Hauptbahnhof',
  String toStop = 'Flughafen BER',
  String tripId = 'trip-re7',
  String routeName = 'RE7',
  Duration rideLength = const Duration(minutes: 15),
  bool cancelled = false,
  bool withEdgeWalks = true,
  Duration firstWalk = const Duration(minutes: 5),
  Duration lastWalk = const Duration(minutes: 3),
}) {
  String at(Duration offset) => departure.add(offset).toUtc().toIso8601String();

  final accessWalk = firstWalk;
  final rideStart = withEdgeWalks ? accessWalk : Duration.zero;
  final rideEnd = rideStart + rideLength;
  final egressWalk = withEdgeWalks ? rideEnd + lastWalk : rideEnd;

  final ride = {
    'mode': 'REGIONAL_RAIL',
    'startTime': at(rideStart),
    'endTime': at(rideEnd),
    'duration': rideLength.inSeconds,
    'tripId': tripId,
    'routeShortName': routeName,
    'displayName': routeName,
    'headsign': toStop,
    'realTime': true,
    'cancelled': cancelled,
    'from': {
      'name': fromStop,
      'lat': 52.525,
      'lon': 13.369,
      'stopId': 'stop-from',
      'track': '12',
      'scheduledDeparture': at(rideStart),
      'departure': at(rideStart),
    },
    'to': {
      'name': toStop,
      'lat': 52.366,
      'lon': 13.503,
      'stopId': 'stop-to',
      'scheduledArrival': at(rideEnd),
      'arrival': at(rideEnd),
    },
    // A stop the train stands at and one it only calls at, so the two-times
    // and one-time cases are both represented, as is a stop with a platform
    // and one without.
    'intermediateStops': [
      {
        'name': 'Ostkreuz',
        'lat': 52.503,
        'lon': 13.469,
        'stopId': 'stop-ostkreuz',
        'track': '9',
        'scheduledArrival': at(rideStart + const Duration(minutes: 5)),
        'arrival': at(rideStart + const Duration(minutes: 7)),
        'scheduledDeparture': at(rideStart + const Duration(minutes: 8)),
        'departure': at(rideStart + const Duration(minutes: 8)),
      },
      {
        'name': 'Schönefeld',
        'lat': 52.389,
        'lon': 13.514,
        'stopId': 'stop-schoenefeld',
        'scheduledArrival': at(rideStart + const Duration(minutes: 11)),
        'arrival': at(rideStart + const Duration(minutes: 11)),
        'scheduledDeparture': at(rideStart + const Duration(minutes: 11)),
        'departure': at(rideStart + const Duration(minutes: 11)),
      },
    ],
  };

  final legs = <Map<String, dynamic>>[
    if (withEdgeWalks)
      {
        'mode': 'WALK',
        'startTime': at(Duration.zero),
        'endTime': at(accessWalk),
        'duration': accessWalk.inSeconds,
        'distance': 420.0,
        // Real walk legs come back with the street path they were routed
        // over; a fixture without one cannot catch that path being lost.
        'legGeometry': {
          'points': 'ohu_Iumq_@?kBhA?',
          'precision': 6,
          'length': 4,
        },
        'from': {'name': 'START', 'lat': 52.520, 'lon': 13.405},
        'to': {'name': fromStop, 'lat': 52.525, 'lon': 13.369},
      },
    ride,
    if (withEdgeWalks)
      {
        'mode': 'WALK',
        'startTime': at(rideEnd),
        'endTime': at(egressWalk),
        'duration': lastWalk.inSeconds,
        'distance': 210.0,
        'legGeometry': {'points': 'ktm_Ic}s_@k@?', 'precision': 6, 'length': 3},
        'from': {'name': toStop, 'lat': 52.366, 'lon': 13.503},
        'to': {'name': 'END', 'lat': 52.362, 'lon': 13.510},
      },
  ];

  return jsonDecode(
        jsonEncode({
          'duration': egressWalk.inSeconds,
          'startTime': at(Duration.zero),
          'endTime': at(egressWalk),
          'transfers': 0,
          'legs': legs,
        }),
      )
      as Map<String, dynamic>;
}

/// A walk the whole way, as the planner answers under `direct`.
Map<String, dynamic> walkItineraryJson({
  required DateTime departure,
  Duration length = const Duration(minutes: 30),
}) {
  final start = departure.toUtc().toIso8601String();
  final end = departure.add(length).toUtc().toIso8601String();
  return {
    'duration': length.inSeconds,
    'startTime': start,
    'endTime': end,
    'transfers': 0,
    'legs': [
      {
        'mode': 'WALK',
        'startTime': start,
        'endTime': end,
        'duration': length.inSeconds,
        'distance': 2000.0,
        'legGeometry': {'points': '', 'precision': 6, 'length': 0},
        'from': {'name': 'START', 'lat': 52.525, 'lon': 13.369},
        'to': {'name': 'END', 'lat': 52.521, 'lon': 13.413},
      },
    ],
  };
}
