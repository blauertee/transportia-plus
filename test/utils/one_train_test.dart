import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/utils/journey_graph.dart';
import 'package:transportia/utils/one_train.dart';

import '../support/journey_fixtures.dart';
import '../support/trip_ways_fixture.dart';
import '../support/two_timetables_fixture.dart';

/// How many trains [rides], each a journey of its own, are on.
int _trains(List<Leg> rides, {bool evenCancelled = false}) => {
  for (final journey in withOneIdPerTrain([
    for (final ride in rides) onlyRides([ride]),
  ], evenCancelled: evenCancelled))
    GraphRide.trainOf(journey.legs.single),
}.length;

/// [ride] under another trip id, with [change] made to what the planner said.
Leg _copy(Leg ride, [Map<String, dynamic> change = const {}]) =>
    Leg.fromJson({...ride.sourceJson!, 'tripId': 'copy', ...change});

/// [json]'s times moved by [by], those at every stop too.
Map<String, dynamic> _moved(Map<String, dynamic> json, Duration by) => {
  for (final MapEntry(:key, :value) in json.entries)
    key: switch (value) {
      final String at when DateTime.tryParse(at) != null && at.contains('T') =>
        DateTime.parse(at).add(by).toIso8601String(),
      final Map<String, dynamic> place => _moved(place, by),
      final List<dynamic> stops => [
        for (final stop in stops)
          stop is Map<String, dynamic> ? _moved(stop, by) : stop,
      ],
      _ => value,
    },
};

void main() {
  // RJX 66 from Budapest to Munich on 30 December 2026: in the Austrian
  // timetable, twice in the German one and in the Hungarian one.
  final austrian = wholeRun('rjx66_at');
  final german = wholeRun('rjx66_delfi');
  final hungarian = wholeRun('rjx66_mav');
  final asLine90 = wholeRun('rjx66_line90');

  group('one train', () {
    test('is told in every timetable that has it', () {
      final copies = [
        for (final run in [austrian, german, hungarian, asLine90])
          stretchOf(run, 'Meidling', 'Salzburg'),
      ];
      expect({for (final ride in copies) ride.tripId}, hasLength(4));
      expect({for (final ride in copies) ride.displayName}, hasLength(3));
      expect(_trains(copies), 1);
      for (final a in copies) {
        for (final b in copies) {
          expect(isOneTrain(a, b), isTrue);
        }
      }
    });

    test('is told wherever each journey gets on and off', () {
      final whole = stretchOf(austrian, 'Wien H', 'Salzburg');
      expect(isOneTrain(whole, stretchOf(german, 'Meidling', 'Linz')), isTrue);
      expect(isOneTrain(whole, stretchOf(german, 'Linz', 'Salzburg')), isTrue);
      expect(isOneTrain(whole, stretchOf(german, 'Budapest', 'Linz')), isTrue);
    });

    test('is one for all, where only a third says so', () {
      final there = stretchOf(austrian, 'Wien H', 'Linz');
      final on = stretchOf(german, 'Linz', 'Salzburg');
      expect(isOneTrain(there, on), isFalse, reason: 'one stop in common');
      expect(_trains([there, on]), 2);
      final whole = stretchOf(hungarian, 'Wien H', 'Salzburg');
      for (final order in [
        [there, on, whole],
        [whole, there, on],
        [on, whole, there],
      ]) {
        expect(_trains(order), 1);
      }
    });

    test('goes by the first to ride it, however the others come together', () {
      final known = withOneIdPerTrain([
        for (final ride in [
          stretchOf(austrian, 'Wien H', 'Linz'),
          stretchOf(german, 'Linz', 'Salzburg'),
          stretchOf(hungarian, 'Wien H', 'Linz'),
          stretchOf(asLine90, 'Wien H', 'Salzburg'),
        ])
          onlyRides([ride]),
      ]);
      expect(
        {for (final journey in known) GraphRide.trainOf(journey.legs.single)},
        {austrian.tripId},
      );
    });

    test('gets in a minute later by another timetable', () {
      final ride = stretchOf(austrian, 'Wien H', 'Linz');
      final to = ride.sourceJson!['to'] as Map<String, dynamic>;
      final later = _copy(ride, {
        'to': {...to, 'scheduledArrival': '2026-12-30T16:44:00Z'},
      });
      expect(isOneTrain(ride, later), isTrue);
    });

    test('is known by the id of the first to ride it, its own ids kept', () {
      final [first, second] = withOneIdPerTrain([
        onlyRides([austrian]),
        onlyRides([german]),
      ]);
      expect(first.legs.single, same(austrian));
      final ride = second.legs.single;
      expect(GraphRide.trainOf(ride), austrian.tripId);
      expect(ride.tripId, german.tripId);
      expect(ride.sourceJson!['tripId'], german.tripId);
      expect(GraphRide.keyOf(ride), GraphRide.keyOf(german));
    });

    test('told once, it stays so with the others', () {
      final all = [
        onlyRides([austrian]),
        onlyRides([german]),
        onlyRides([hungarian]),
      ];
      final [_, second, _] = withOneIdPerTrain(all);
      // The second on screen, among all of them as they are stored.
      final again = withOneIdPerTrain([second, ...all]);
      expect(again.first, same(second));
      expect({
        for (final it in again) GraphRide.trainOf(it.legs.single),
      }, hasLength(1));
      expect(withOwnIds(second).legs.single.knownAs, isNull);
    });

    test('past midnight and in two time zones', () {
      // Nine hours on, into the 31st.
      Leg moved(Leg ride) =>
          Leg.fromJson(_moved(ride.sourceJson!, const Duration(hours: 9)));
      final late = moved(stretchOf(austrian, 'Budapest-K', 'Linz'));
      expect(late.startTime.day, isNot(late.endTime.day));
      expect(isOneTrain(late, moved(german)), isTrue);
      expect(isOneTrain(late, german), isFalse, reason: 'another run');
    });
  });

  group('two trains stay two', () {
    test('coupled from Vienna to Salzburg, by every stop and minute', () {
      final toBregenz = stretchOf(wholeRun('rjx866_at'), 'Wien H', 'Salzburg');
      final toMunich = stretchOf(austrian, 'Wien H', 'Salzburg');
      expect(toBregenz.scheduledStartTime, toMunich.scheduledStartTime);
      expect(toBregenz.scheduledEndTime, toMunich.scheduledEndTime);
      expect(isOneTrain(toBregenz, toMunich), isFalse);
      expect(_trains([toBregenz, toMunich, german, asLine90]), 2);
    });

    test('the halves of Munich’s S1, under one name', () {
      final airport = wholeRun('s1_airport');
      final freising = wholeRun('s1_freising');
      expect(airport.displayName, freising.displayName);
      // Also as far as both go together.
      for (final to in ['Neufahrn', 'Laim']) {
        final (a, b) = (
          stretchOf(airport, 'Marienplatz', to),
          stretchOf(freising, 'Marienplatz', to),
        );
        expect(a.scheduledStartTime, b.scheduledStartTime);
        expect(isOneTrain(a, b), isFalse);
      }
    });

    test('the halves of the RB20, to one end at one time', () {
      final (one, other) = (wholeRun('rb20_30010'), wholeRun('rb20_30060'));
      expect(one.headsign, other.headsign);
      expect(
        isOneTrain(
          stretchOf(one, 'Aachen, Hbf', 'Herzogenrath, Bf'),
          stretchOf(other, 'Aachen, Hbf', 'Herzogenrath, Bf'),
        ),
        isFalse,
      );
    });

    test('halves under one number, once they part', () {
      // As if the timetable had given both halves of the S1 the same.
      final airport = wholeRun('s1_airport');
      final freising = _copy(wholeRun('s1_freising'), {
        'tripShortName': airport.tripShortName,
      });
      expect(isOneTrain(airport, freising), isFalse);
      // A third that leaves before they part is on either: neither is taken
      // for the other because of it.
      final third = Leg.fromJson({
        ...stretchOf(airport, 'Marienplatz', 'Laim').sourceJson!,
        'tripId': 'third',
      });
      expect(isOneTrain(third, airport), isTrue);
      expect(isOneTrain(third, freising), isTrue);
      for (final order in [
        [third, airport, freising],
        [airport, third, freising],
        [airport, freising, third],
      ]) {
        expect(_trains(order), 3);
      }
    });

    test('a line every few minutes', () {
      final next = Leg.fromJson({
        ..._moved(german.sourceJson!, const Duration(minutes: 10)),
        'tripId': 'next',
      });
      expect(isOneTrain(german, next), isFalse);
    });

    test('both ways through one station at one minute', () {
      final there = stretchOf(german, 'Meidling', 'Linz');
      final json = there.sourceJson!;
      Map<String, dynamic> turned(Object? place) => {
        ...place! as Map<String, dynamic>,
      };
      // Leaves St. Pölten as the other does, back the way that came.
      final back = _copy(there, {
        'from': turned(json['to'])
          ..['scheduledDeparture'] = '2026-12-30T15:15:00Z',
        'to': turned(json['from'])
          ..['scheduledArrival'] = '2026-12-30T16:23:00Z',
      });
      expect(isOneTrain(there, back), isFalse);
    });

    test('without a number, by name and minute alone', () {
      final nameless = {'tripShortName': null};
      expect(isOneTrain(german, _copy(german, nameless)), isFalse);
      expect(
        isOneTrain(_copy(austrian, nameless), _copy(german, nameless)),
        isTrue,
        reason: 'one trip id is one train, whatever it is called',
      );
      final two = {'tripShortName': '66/1013'};
      expect(isOneTrain(german, _copy(german, two)), isFalse);
      // A line, not a train.
      final line = {'tripShortName': 'S66'};
      expect(isOneTrain(german, _copy(german, line)), isFalse);
    });

    test('a bus instead of it, and buses and trams at all', () {
      for (final mode in ['BUS', 'TRAM', 'SUBWAY', 'COACH']) {
        final other = _copy(german, {'mode': mode});
        expect(isOneTrain(german, other), isFalse);
        expect(
          isOneTrain(
            other,
            Leg.fromJson({...other.sourceJson!, 'tripId': 'x'}),
          ),
          isFalse,
        );
      }
    });

    test('another number in another country at the same time', () {
      // One number for two runs that never meet.
      final elsewhere = _copy(wholeRun('rb20_30010'), {'tripShortName': '66'});
      expect(isOneTrain(german, elsewhere), isFalse);
      expect(_trains([german, elsewhere, austrian]), 2);
    });

    test('cancelled in one timetable and running in the other', () {
      final off = wholeRun('re1_cancelled');
      final on = wholeRun('re1_runs');
      expect(off.cancelled || off.from.cancelled, isTrue);
      expect(isOneTrain(off, on), isFalse);
      expect(_trains([off, on]), 2);
      expect(_trains([off, on], evenCancelled: true), 1);
      // From Bochum on it is not to be had, which the Swiss don't know.
      final swiss = stretchOf(wholeRun('ice107_ch'), 'Basel SBB', 'Bern');
      final germanEnd = stretchOf(
        wholeRun('ice107_delfi'),
        'Basel SBB',
        'Bern',
      );
      expect(isOneTrain(swiss, germanEnd), isFalse);
      expect(
        withTimesOfCopies(onlyRides([swiss]), [
          onlyRides([germanEnd]),
        ]).legs.single,
        same(swiss),
      );
    });
  });

  group('live times of a copy', () {
    Leg shared(Leg ride, List<Leg> others) =>
        withTimesOfCopies(onlyRides([ride]), [
          for (final other in others) onlyRides([other]),
        ]).legs.single;

    test('are those of the same stretch', () {
      // 12 minutes late at Linz by the German and the Hungarian data; the
      // Austrian timetable knows nothing of it.
      final ride = stretchOf(austrian, 'Meidling', 'Linz');
      expect(ride.realTime, isFalse);
      final running = shared(ride, [asLine90, german]);
      expect(running.realTime, isTrue);
      expect(running.startTime, DateTime.utc(2026, 12, 30, 15, 46));
      expect(running.endTime, DateTime.utc(2026, 12, 30, 16, 56));
      expect(running.scheduledStartTime, ride.scheduledStartTime);
      expect(running.tripId, austrian.tripId);
      expect(running.to.track, '5A-F');
      expect(running.to.scheduledTrack, '5');
      // The snapshot says what the ride says.
      final read = Leg.fromJson(running.sourceJson!);
      expect(read.tripId, austrian.tripId);
      expect(read.endTime, running.endTime);
      expect(read.from.stopId, ride.from.stopId);
    });

    test('are not taken where it has its own, or the copy has none', () {
      final ride = stretchOf(german, 'Meidling', 'Linz');
      expect(shared(ride, [hungarian]), same(ride));
      final silent = stretchOf(austrian, 'Meidling', 'Linz');
      expect(shared(silent, [asLine90]), same(silent));
    });

    test('are not taken from a ride that leaves out a part of it', () {
      final ride = stretchOf(austrian, 'Wien H', 'Linz');
      expect(shared(ride, [stretchOf(german, 'Meidling', 'Linz')]), same(ride));
    });
  });

  group('a stretch of a ride', () {
    test('is cut by what another timetable calls its ends', () {
      final cut = cutTo(
        german,
        austrian.intermediateStops.firstWhere(
          (it) => it.name.startsWith('St.'),
        ),
        austrian.to,
      )!;
      expect(cut.from.name, 'St.Pölten Hbf');
      expect(cut.to.name, 'München Hbf');
      expect(cutTo(german, austrian.to, austrian.from), isNull);
      expect(cutTo(german, austrian.from, wholeRun('rb20_30010').to), isNull);
    });

    test('of a loop is from the first call to the last', () {
      Map<String, dynamic> call(String name, double lon, int minute) => {
        'name': name,
        'stopId': name,
        'lat': 52.5,
        'lon': lon,
        for (final key in ['Arrival', 'Departure'])
          'scheduled$key': DateTime.utc(
            2030,
            6,
            1,
            8,
            minute,
          ).toIso8601String(),
        for (final key in ['arrival', 'departure'])
          key: DateTime.utc(2030, 6, 1, 8, minute).toIso8601String(),
      };
      // Round once and on: past Mitte twice, and stops nearer than a station
      // is long.
      final loop = _copy(german, {
        'from': call('Mitte', 13, 0),
        'intermediateStops': [
          call('Park', 13.003, 4),
          call('Mitte', 13, 20),
          call('Park', 13.003, 24),
        ],
        'to': call('Markt', 13.2, 40),
      });
      final cut = cutTo(loop, loop.from, loop.intermediateStops.last)!;
      expect(cut.intermediateStops.map((it) => it.name), ['Park', 'Mitte']);
      expect(cut.to.name, 'Park');
      final other = Leg.fromJson({...loop.sourceJson!, 'tripId': 'other'});
      expect(isOneTrain(loop, other), isTrue);
      final nextRound = Leg.fromJson({
        ..._moved(loop.sourceJson!, const Duration(minutes: 20)),
        'tripId': 'next',
      });
      expect(isOneTrain(loop, nextRound), isFalse);
    });
  });

  test('journeys with nothing to learn stay themselves', () {
    final journeys = [
      timed([s5, ice597, re50]),
      timed([re1, ice597, ic2447]),
      journey(
        departure: DateTime(2030, 6, 1, 8),
        rides: const [FixtureRide(alexanderplatz, hauptbahnhof, tripId: 'u5')],
      ),
    ];
    expect(withOneIdPerTrain(journeys), same(journeys));
    expect(withOneIdPerTrain(const []), isEmpty);
    expect(withTimesOfCopies(journeys.first, const []), same(journeys.first));
  });
}
