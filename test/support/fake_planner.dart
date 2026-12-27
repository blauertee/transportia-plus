import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:transportia/api/transitous_api_exception.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/transitous/itinerary_id.dart';
import 'package:transportia/services/journey_graph_service.dart';

import 'journey_fixtures.dart';

/// A planner answering `/refresh-itinerary` as MOTIS does a journey it can
/// plan whole: with [id], each leg as asked, and a walk wherever it was
/// asked for one, taking the time between the two rides. Two street legs in
/// a row it refuses, as MOTIS does.
///
/// Legs come out of [known], the journeys the test put together, so they
/// keep everything about them; any other ride is made from the request,
/// with the fixtures' stop names.
JoinedJourneyFetcher plannerOf(
  Iterable<Itinerary> known, {
  String id = 'planned',
}) {
  final answer = _answerOf(known, id);
  return (asked, _) async => answer(asked);
}

Itinerary Function(ItineraryId asked) _answerOf(
  Iterable<Itinerary> known,
  String id,
) {
  final legs = {
    for (final journey in known)
      for (final leg in journey.legs) _keyOf(LegId.fromLeg(leg)): leg,
  };
  return (asked) {
    for (var i = 1; i < asked.legs.length; i++) {
      if (asked.legs[i - 1].tripId.isEmpty && asked.legs[i].tripId.isEmpty) {
        throw TransitousApiException(
          'itinerary id: invalid leg structure '
          '(two consecutive non-transit legs)',
          statusCode: 400,
        );
      }
    }
    final answer = [
      for (final legId in asked.legs)
        legs[_keyOf(legId)]?.sourceJson ??
            (legId.tripId.isEmpty ? _street(legId) : _ride(legId)),
    ];
    return Itinerary.fromJson({
      'id': id,
      'duration': asked.legs.last.scheduledEnd
          .difference(asked.legs.first.scheduledStart)
          .inSeconds,
      'startTime': answer.first['startTime'],
      'endTime': answer.last['endTime'],
      'transfers': asked.legs.where((leg) => leg.tripId.isNotEmpty).length - 1,
      'legs': answer,
    });
  };
}

/// A client whose `/refresh-itinerary` is [plannerOf] [known], for widget
/// tests going through the app's own requests, and whose every search finds
/// [found]. Everything else is out of reach.
TransitousClient plannerClient([
  Iterable<Itinerary> known = const [],
  List<Itinerary>? found,
]) {
  final answerTo = _answerOf(known, 'planned');
  return TransitousClient(
    httpClient: MockClient((request) async {
      if (found != null && request.url.path.endsWith('/plan')) {
        return http.Response(
          jsonEncode({
            'itineraries': [for (final journey in found) journey.sourceJson],
            'direct': <Object>[],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      final isRefresh =
          request.method == 'POST' &&
          request.url.path.endsWith('refresh-itinerary');
      if (!isRefresh) throw http.ClientException('offline');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final Itinerary answer;
      try {
        answer = answerTo(
          ItineraryId.fromJson(body['id'] as Map<String, dynamic>),
        );
      } on TransitousApiException catch (e) {
        return http.Response(jsonEncode({'error': e.message}), e.statusCode!);
      }
      return http.Response(
        jsonEncode(answer.sourceJson),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }),
  );
}

String _keyOf(LegId leg) =>
    '${leg.mode}|${leg.tripId}|${leg.fromId}|${leg.toId}|'
    '${leg.fromLat},${leg.fromLon}|${leg.toLat},${leg.toLon}|'
    '${leg.scheduledStart.millisecondsSinceEpoch}-'
    '${leg.scheduledEnd.millisecondsSinceEpoch}';

String _at(DateTime time) => time.toUtc().toIso8601String();

/// The fixtures' stations by stop id, to name a stop the request only
/// gives the id of.
final _names = {
  for (final place in [hauptbahnhof, alexanderplatz, ostkreuz, potsdam, zoo])
    place.stopId: place.name,
};

Map<String, dynamic> _place(String id, double lat, double lon) => {
  'name': _names[id] ?? (id.isEmpty ? 'Street' : id),
  if (id.isNotEmpty) 'stopId': id,
  'lat': lat,
  'lon': lon,
};

/// The walk the planner works out for [asked], or the way in another mode:
/// all the time it was given.
Map<String, dynamic> _street(LegId asked) => {
  'mode': asked.mode,
  'startTime': _at(asked.scheduledStart),
  'endTime': _at(asked.scheduledEnd),
  'duration': asked.scheduledEnd.difference(asked.scheduledStart).inSeconds,
  'distance': 120.0,
  'legGeometry': {'points': 'ktm_Ic}s_@k@?', 'precision': 6, 'length': 3},
  'from': _place(asked.fromId, asked.fromLat, asked.fromLon),
  'to': _place(asked.toId, asked.toLat, asked.toLon),
};

/// [asked] as the planner finds it in the timetable.
Map<String, dynamic> _ride(LegId asked) => {
  'mode': asked.mode,
  'tripId': asked.tripId,
  'displayName': asked.displayName,
  'routeShortName': asked.displayName,
  'startTime': _at(asked.scheduledStart),
  'endTime': _at(asked.scheduledEnd),
  'scheduledStartTime': _at(asked.scheduledStart),
  'scheduledEndTime': _at(asked.scheduledEnd),
  'duration': asked.scheduledEnd.difference(asked.scheduledStart).inSeconds,
  'realTime': false,
  'scheduled': true,
  'from': {
    ..._place(asked.fromId, asked.fromLat, asked.fromLon),
    'departure': _at(asked.scheduledStart),
    'scheduledDeparture': _at(asked.scheduledStart),
  },
  'to': {
    ..._place(asked.toId, asked.toLat, asked.toLon),
    'arrival': _at(asked.scheduledEnd),
    'scheduledArrival': _at(asked.scheduledEnd),
  },
};
