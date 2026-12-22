import 'dart:convert';
import 'dart:io';

import 'package:transportia/models/itinerary.dart';

/// `plan_trip_plans.json`: Alexanderplatz → Augustusplatz, Leipzig, on a
/// Saturday morning. Three real itineraries, and a fourth joined from two.
final Map<String, dynamic> _response =
    jsonDecode(
          File(
            'test/fixtures/transitous/plan_trip_plans.json',
          ).readAsStringSync(),
        )
        as Map<String, dynamic>;

/// A fresh copy of the [index]th itinerary's JSON.
Map<String, dynamic> _raw(int index) =>
    jsonDecode(jsonEncode((_response['itineraries'] as List)[index]))
        as Map<String, dynamic>;

/// S5, a 3 min change at Berlin Hbf, ICE 597, tram 4.
Itinerary tripPlanA() => Itinerary.fromJson(_raw(0));

/// U5, ICE 91 half an hour after ICE 597, tram 4.
Itinerary tripPlanU5() => Itinerary.fromJson(_raw(1));

/// S3, ICE 373 from Berlin Hbf, IC 2235 via Halle, tram 15.
Itinerary tripPlanB() => Itinerary.fromJson(_raw(2));

/// A's S5 to Berlin Hbf, then the U5 journey's ICE 91 onward: the backup
/// for A's tight change, as "Backup from here" finds it.
Itinerary tripPlanC() {
  final a = _raw(0);
  final u5 = _raw(1);
  final aLegs = a['legs'] as List;
  final u5Legs = u5['legs'] as List;
  final ice = u5Legs.indexWhere((l) => (l as Map)['displayName'] == 'ICE 91');
  // A's walk at Berlin Hbf, but to ICE 91's track rather than ICE 597's.
  final walk = Map<String, dynamic>.of(aLegs[2] as Map<String, dynamic>)
    ..['to'] = (u5Legs[ice] as Map)['from'];
  final start = DateTime.parse(a['startTime'] as String);
  final end = DateTime.parse(u5['endTime'] as String);
  return Itinerary.fromJson({
    ...u5,
    'startTime': a['startTime'],
    'duration': end.difference(start).inSeconds,
    'legs': [...aLegs.sublist(0, 2), walk, ...u5Legs.sublist(ice)],
  });
}

/// Legs [start] to [end] (exclusive) of the [index]th itinerary, as an
/// itinerary of their own with the planner's JSON: half of a journey, as a
/// search to or from a station partway along it returns.
Itinerary tripPlanSlice(int index, int start, [int? end]) {
  final raw = _raw(index);
  final legs = (raw['legs'] as List).sublist(start, end);
  return Itinerary.fromJson({
    ...raw,
    'startTime': (legs.first as Map)['startTime'],
    'endTime': (legs.last as Map)['endTime'],
    'legs': legs,
  });
}

/// Plan A with its S5 [minutes] late and both trains reporting live, as on
/// the day: late enough, and the change at Berlin Hbf is gone.
Itinerary tripPlanALate(int minutes) {
  final raw = _raw(0);
  final legs = raw['legs'] as List;
  String later(String at) => DateTime.parse(
    at,
  ).add(Duration(minutes: minutes)).toUtc().toIso8601String();
  final s5 = legs[1] as Map<String, dynamic>;
  final walk = legs[2] as Map<String, dynamic>;
  final ice = legs[3] as Map<String, dynamic>;
  s5['realTime'] = true;
  ice['realTime'] = true;
  s5['endTime'] = later(s5['endTime'] as String);
  final to = s5['to'] as Map<String, dynamic>;
  to['arrival'] = later(to['arrival'] as String);
  walk['startTime'] = later(walk['startTime'] as String);
  final from = walk['from'] as Map<String, dynamic>;
  if (from['arrival'] case final String arrival)
    from['arrival'] = later(arrival);
  return Itinerary.fromJson(raw);
}

/// Plan B with its ICE 373 cancelled.
Itinerary tripPlanBCancelled() {
  final raw = _raw(2);
  final ice = (raw['legs'] as List)[3] as Map<String, dynamic>;
  ice['cancelled'] = true;
  ice['realTime'] = true;
  return Itinerary.fromJson(raw);
}

/// Plan A to Leipzig Hbf, then a walk to another tram stop there and a tram
/// 20 min later: both stops without a parent station, so the change shares
/// no stop id with A's, as a plan joined in the app can have it.
Itinerary tripPlanATramFromAnotherStop() {
  final raw = _raw(0);
  final legs = raw['legs'] as List;
  String later(String at) => DateTime.parse(
    at,
  ).add(const Duration(minutes: 20)).toUtc().toIso8601String();
  final walk = legs[4] as Map<String, dynamic>;
  final tram = legs[5] as Map<String, dynamic>;
  final last = legs[6] as Map<String, dynamic>;
  final stop = Map<String, dynamic>.of(tram['from'] as Map<String, dynamic>)
    ..['stopId'] = 'de-DELFI_de:14713:13000::05';
  walk['to'] = stop;
  tram['from'] = stop;
  tram['tripId'] = 'later-tram';
  for (final leg in [tram, last]) {
    for (final key in [
      'startTime',
      'endTime',
      'scheduledStartTime',
      'scheduledEndTime',
    ]) {
      if (leg[key] case final String at) leg[key] = later(at);
    }
  }
  raw['endTime'] = last['endTime'];
  return Itinerary.fromJson(raw);
}
