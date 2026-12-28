import 'dart:convert';
import 'dart:io';

import 'package:transportia/models/itinerary.dart';

/// The [index]th itinerary of a capture, or the one it is, with its legs as
/// [edit] leaves them.
Itinerary capturedItinerary(
  String file, {
  int index = 0,
  void Function(List<Map<String, dynamic>> legs)? edit,
}) {
  final json =
      jsonDecode(File('test/fixtures/transitous/$file.json').readAsStringSync())
          as Map<String, dynamic>;
  final all = json['itineraries'] as List? ?? [json];
  final itinerary = all[index] as Map<String, dynamic>;
  edit?.call((itinerary['legs'] as List).cast<Map<String, dynamic>>());
  return Itinerary.fromJson(itinerary);
}

/// [leg] leaves [minutes] earlier than planned, by live data.
void leavesEarlier(Map<String, dynamic> leg, int minutes) {
  String earlier(Object? at) => DateTime.parse(
    at! as String,
  ).subtract(Duration(minutes: minutes)).toUtc().toIso8601String();
  leg['realTime'] = true;
  leg['startTime'] = earlier(leg['startTime']);
  final from = leg['from'] as Map<String, dynamic>;
  if (from['departure'] != null) from['departure'] = earlier(from['departure']);
}
