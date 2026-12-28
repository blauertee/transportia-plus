import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/utils/journey_bars.dart';
import 'package:transportia/utils/journey_line.dart';
import 'package:transportia/utils/strip_lanes.dart';

import '../support/journey_fixtures.dart';
import '../support/trip_ways_fixture.dart';

/// Where the clock stands at [now], with a bar of 100 for each leg of [legs],
/// or for every one, and 20 between two.
double _clock(Itinerary journey, DateTime now, {Set<int>? legs}) {
  final shown = legs ?? {for (var i = 0; i < journey.legs.length; i++) i};
  final bars = [
    for (final (at, leg) in shown.indexed)
      PlacedBar(
        JourneyBar(
          leg: journey.legs[leg],
          key: '$leg',
          start: 0,
          end: 1,
          names: const [],
          stretches: true,
        ),
        left: at * 120,
        width: 100,
      ),
  ];
  return clockOnStrip(JourneyLine(journey, now: now), bars);
}

void main() {
  const home = FixturePlace('Home', 52.5174, 13.4132);
  const there = FixturePlace('There', 52.5251, 13.3700);

  test('on a walk alone it is as far along as the walk', () {
    final walk = underOwnSteam(home, there, leaves: at(8, 0), minutes: 40);
    expect(_clock(walk, at(8, 0)), 0);
    expect(_clock(walk, at(8, 2)), 5);
    expect(_clock(walk, at(8, 20)), 50);
    expect(_clock(walk, at(8, 40)), 100);
    expect(_clock(walk, at(9, 0)), 100);
  });

  test('on the walk to the first ride, and on the one from the last', () {
    // Walk 07:55, S5 08:00 to 08:08, walk until 08:13.
    final journey = timed([s5], start: home, end: there);
    expect(_clock(journey, at(7, 56)), 20);
    expect(_clock(journey, at(8, 2)), 145);
    expect(_clock(journey, at(8, 9)), 260);
    expect(_clock(journey, at(8, 13)), 340);
  });

  test('at a change, on the walk and then in the wait after it', () {
    // 08:08 to 08:11 on foot, then until 08:30.
    final journey = timed([s5, ice597]);
    expect(_clock(journey, DateTime(2030, 6, 1, 8, 9, 30)), 170);
    expect(_clock(journey, at(8, 11)), 220);
    expect(_clock(journey, DateTime(2030, 6, 1, 8, 20, 30)), 230);
    expect(_clock(journey, at(8, 30)), 240);
    // Without a bar for the walk, between the two rides.
    expect(_clock(journey, at(8, 19), legs: {0, 2}), 110);
  });
}
