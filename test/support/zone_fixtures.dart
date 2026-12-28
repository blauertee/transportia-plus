import 'dart:convert';
import 'dart:io';

import 'package:transportia/models/itinerary.dart';

List<Itinerary> _plan(String name) => [
  for (final journey
      in (jsonDecode(
                File('test/fixtures/transitous/$name.json').readAsStringSync(),
              )
              as Map<String, dynamic>)['itineraries']
          as List)
    Itinerary.fromJson(journey as Map<String, dynamic>),
];

/// `plan_london_paris.json`: a Eurostar each, from London St Pancras to Paris
/// Gare du Nord on 29 December 2026. The first leaves at 11:31 by the clock in
/// London and gets in at 14:49 by that in Paris, 2h 18m later.
List<Itinerary> londonToParisResults() => _plan('plan_london_paris');
Itinerary londonToParis() => londonToParisResults().first;

/// The Lake Shore Limited of `plan_new_york_chicago.json`: 15:40 in New York to
/// 10:12 in Chicago the next morning, 19h 32m later.
Itinerary newYorkToChicago() => _plan('plan_new_york_chicago').last;

/// `plan_los_angeles.json`: 09:08 to 09:31 there.
Itinerary losAngeles() => _plan('plan_los_angeles').single;

/// `plan_mumbai.json`: 11:50 to 12:20 there.
Itinerary mumbai() => _plan('plan_mumbai').single;
