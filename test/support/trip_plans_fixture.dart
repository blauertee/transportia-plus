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
  return Itinerary.fromJson({
    ...u5,
    'startTime': a['startTime'],
    'legs': [...aLegs.sublist(0, 3), ...u5Legs.sublist(ice)],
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
