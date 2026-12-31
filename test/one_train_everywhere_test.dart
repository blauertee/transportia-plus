import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/models/trip_group.dart';
import 'package:transportia/services/journey_graph_service.dart';
import 'package:transportia/utils/journey_graph.dart';
import 'package:transportia/utils/journey_trouble.dart';
import 'package:transportia/utils/plan_names.dart';
import 'package:transportia/utils/plan_parts.dart';
import 'package:transportia/utils/still_works.dart';
import 'package:transportia/utils/trip_plan_relations.dart';
import 'package:transportia/utils/trip_plan_summary.dart';
import 'package:transportia/utils/trip_ways.dart';
import 'package:transportia/utils/walk_target.dart' show isOneStation;
import 'package:transportia/utils/way_branches.dart';
import 'package:transportia/utils/way_on.dart';
import 'package:transportia/widgets/journey/journey_bars.dart';
import 'package:transportia/widgets/saved_trip_card.dart';

import 'support/evening_plans_fixture.dart' show delayRide;
import 'support/fake_planner.dart';
import 'support/phone_zone.dart';
import 'support/trip_ways_fixture.dart';
import 'support/two_timetables_fixture.dart';

/// ICE 91 is in the German and in the Austrian timetable, under two trip ids.
/// A trip with one in Plan A and the other in Plan B is on one train.

Leg _ice(Itinerary journey) =>
    journey.legs.firstWhere((leg) => leg.displayName == 'ICE 91');

DateTime _on(int hour, int minute) => DateTime.utc(2027, 1, 4, hour, minute);

const _late = Duration(minutes: 11);

/// [journeys] as the plans of a trip whose live times were asked for in one go.
List<SavedTrip> _checkedTogether(List<Itinerary> journeys) => [
  for (final plan in plansOf(journeys))
    plan.withLiveItinerary(plan.itinerary, at: _on(8, 0)),
];

void main() {
  usePhoneZoneHere('Europe/Berlin');
  // Boarded at Südkreuz in one and at Berlin Hbf in the other.
  final a = fexToAustrian();
  final b = busToGerman();

  test('the captures really are one train under two ids', () {
    expect(_ice(a).tripId, isNot(_ice(b).tripId));
    expect(_ice(a).from.stopId, isNot(_ice(b).from.stopId));
    expect(_ice(a).endTime, _ice(b).endTime);
  });

  group('the Mesh', () {
    test('draws it once, from the first boarding on', () {
      final graph = JourneyGraph.build([a, b]);
      final ices = graph.rides.where(
        (ride) => ride.leg.displayName == 'ICE 91',
      );
      expect(ices, hasLength(1));
      expect(ices.single.itineraries, [0, 1]);
      expect(ices.single.start, _ice(b).startTime);
      expect(ices.single.end, _ice(b).endTime);
    });

    test('draws what one search finds as one train, and the change to it', () {
      final (:german, :austrian) = oneSearch();
      final graph = JourneyGraph.build([german, austrian]);
      expect(graph.rides.map((ride) => ride.leg.displayName), [
        'S3',
        'ICE 91',
        '4',
      ]);
      final onto = graph.changes.where(
        (change) => change.to.leg.displayName == 'ICE 91',
      );
      expect(onto.single.itineraries, [0, 1]);
    });
  });

  group('the plans combine at it', () {
    test('every way to it goes with every way on', () {
      final ways = TripWays(plansOf([a, b])).all;
      expect(ways.map((way) => ridesIn(way.itinerary)), [
        'FEX (21853) ICE 91 4',
        'M41 ICE 91',
        'FEX (21853) ICE 91',
        'M41 ICE 91 4',
      ]);
      // Each keeps the train as its way to it has it: the walk leads there.
      expect(_ice(ways[2].itinerary).tripId, _ice(a).tripId);
      expect(_ice(ways[3].itinerary).tripId, _ice(b).tripId);
    });

    test('also where it goes on further and its stops have other names', () {
      final austrian = stretchOf(wholeRun('rjx66_at'), 'Wien H', 'Linz');
      final hungarian = stretchOf(wholeRun('rjx66_mav'), 'Wien H', 'Salzburg');
      const start = TransitPlace(name: 'Karlsplatz', lat: 48.2, lon: 16.37);
      const end = TransitPlace(name: 'Hallstatt', lat: 47.56, lon: 13.65);
      final ways = TripWays(
        _checkedTogether([
          sentAs([
            feeder('D', start, austrian.from, (15, 5)),
            austrian,
            feeder('150', austrian.to, end, (17, 30)),
          ]),
          sentAs([
            feeder('U1', start, hungarian.from, (15, 10)),
            hungarian,
            feeder('200', hungarian.to, end, (18, 30)),
          ]),
        ]),
      ).all;
      expect(isOneStation(austrian.to, wholeRun('rjx66_mav').to), isFalse);
      expect(ways.map((way) => ridesIn(way.itinerary)), [
        'D RJX 66 150',
        'U1 xpress 66 200',
        'D xpress 66 200',
        'U1 xpress 66 150',
      ]);
      final cut = ways.last.rides[1];
      expect(cut.to.name, 'Linz Hbf');
      expect(cut.endTime, ways.first.rides[1].endTime);
      expect(cut.tripId, hungarian.tripId);
    });

    test('a rider who gets it gets it on every way', () {
      // They said so of Plan A, whose bus gets in after it has left. Its ride
      // ends at Linz, so the way on to Salzburg is on Plan B's.
      final austrian = stretchOf(wholeRun('rjx66_at'), 'Wien H', 'Linz');
      final hungarian = stretchOf(wholeRun('rjx66_mav'), 'Wien H', 'Salzburg');
      const start = TransitPlace(name: 'Karlsplatz', lat: 48.2, lon: 16.37);
      const end = TransitPlace(name: 'Hallstatt', lat: 47.56, lon: 13.65);
      final bus = feeder('D', start, austrian.from, (15, 5));
      final late = {...bus.sourceJson!};
      delayRide(late, const Duration(minutes: 40));
      final plans = plansOf([
        sentAs([
          Leg.fromJson(late),
          walkOver(Leg.fromJson(late), austrian),
          austrian,
          feeder('150', austrian.to, end, (17, 30)),
        ]),
        sentAs([
          feeder('U1', start, hungarian.from, (15, 10)),
          hungarian,
          feeder('200', hungarian.to, end, (18, 30)),
        ]),
      ]);
      PlanBreak? breakOnTheWayOn(Set<String> takenAnyway) {
        final trip = TripWays(
          plans,
          open: plans.first.itinerary,
          openAs: plans.first,
          takenAnyway: takenAnyway,
        );
        final way = trip.all.firstWhere(
          (way) => ridesIn(way.itinerary) == 'D xpress 66 200',
        );
        return PlanBreak.of(way.itinerary, takenAnyway: takenAnyway);
      }

      expect(breakOnTheWayOn(const {})?.change?.departing, isNotNull);
      expect(breakOnTheWayOn({austrian.tripId!}), isNull);
    });

    test('a way combined at it gets an id from the planner', () async {
      for (final way in TripWays(plansOf([a, b])).all.skip(2)) {
        final (:journey, :problem) = await JourneyGraphService.wayToKeep(
          way,
          fetch: plannerOf([a, b]),
        );
        expect(problem, isNull);
        expect(journey!.id, 'planned');
        expect(ridesIn(journey), ridesIn(way.itinerary));
      }
    });

    test('the itinerary has the other ways to and from it', () {
      final plans = plansOf([a, b]);
      final trip = TripWays(plans, open: a, openAs: plans.first);
      final branches = branchesOf(trip, now: _on(8, 0));
      expect(branches.map((it) => ridesIn(it.way.itinerary)), ['M41 ICE 91 4']);
      expect(branches.first.backOn, same(_ice(a)));
    });

    test('a later way on from it is there for when the change is missed', () {
      final (:german, :austrian) = oneSearch();
      // The next tram, off the ICE of the other timetable.
      final json = austrian.sourceJson!;
      final legs = (json['legs'] as List).cast<Map<String, dynamic>>();
      final later = Itinerary.fromJson({
        ...json,
        'legs': [
          for (final leg in legs)
            switch (leg['displayName']) {
              'ICE 91' => _ice(german).sourceJson,
              '4' => () {
                final next = {
                  ...leg,
                  'tripId': 'next-tram',
                  'from': {...leg['from'] as Map<String, dynamic>},
                  'to': {...leg['to'] as Map<String, dynamic>},
                };
                delayRide(next, const Duration(minutes: 10));
                return {
                  ...next,
                  'scheduledStartTime': next['startTime'],
                  'scheduledEndTime': next['endTime'],
                };
              }(),
              _ => leg,
            },
        ],
      });
      final relation = summarizePlan(
        plansOf([austrian]).single,
        plansOf([later]).single,
      ).relation;
      expect(relation.role, PlanRole.missedChange);
      expect(relation.station, 'Leipzig Hbf');
    });
  });

  group('on the day', () {
    test('without its FEX, the bus of Plan B gets to the train', () {
      final noFex = fexToAustrian(cancelled: 'FEX (21853)');
      final plans = plansOf([noFex, b]);
      final trip = TripWays(plans, open: noFex, openAs: plans.first);
      final soonest = soonestArrival(trip, now: _on(8, 30))!;
      expect(ridesIn(soonest.itinerary), 'M41 ICE 91 4');
      expect(soonest.arrives, a.endTime);
      expect(soonest.keepsArrivalOf(noFex), isTrue);
      final trouble = JourneyTrouble.of(
        noFex,
        now: _on(8, 30),
        instead: soonest,
      );
      expect(
        trouble.lost.where((leg) => leg.isRide),
        isEmpty,
        reason: 'the ICE and the tram hold',
      );
      expect(trouble.isArrivalLost, isFalse);
    });

    test('without its tram, the walk of Plan B carries on', () {
      final noTram = fexToAustrian(cancelled: '4');
      final plans = plansOf([noTram, b]);
      final trip = TripWays(plans, open: noTram, openAs: plans.first);
      // Under way on the ICE.
      final soonest = soonestArrival(trip, now: _on(9, 30))!;
      expect(ridesIn(soonest.itinerary), 'FEX (21853) ICE 91');
      expect(soonest.arrives, b.endTime);
      expect(wayOnOf(trip, now: _on(9, 30))!.staysOnTo, isNull);
    });
  });

  test('removing a plan asks for its two sides, and keeps the way on', () {
    final plans = plansOf([a, b]);
    final removal = PlanRemoval.of(plans, plans.first);
    expect(removal.asks, isTrue);
    // Without the FEX, and without the tram.
    expect(removal.parts.map((part) => ridesIn(part.left!.itinerary)), [
      'M41 ICE 91 4',
      'FEX (21853) ICE 91',
    ]);
  });

  test('neither plan is called by the train both take', () {
    expect(planNames([a, b]).map((name) => name!.text), [
      'FEX 09:54',
      'M41 09:47',
    ]);
  });

  group('live times', () {
    final (:german, :austrian) = oneSearch(germanLate: _late);
    TripGroup running(List<Itinerary> plans) =>
        TripGroup.fromTrips(_checkedTogether(plans)).single.asItRuns;

    test('of one copy are used where the other has none', () {
      final plan = running([austrian, german]).main.itinerary;
      expect(_ice(austrian).realTime, isFalse);
      expect(_ice(plan).realTime, isTrue);
      expect(_ice(plan).startTime, _ice(austrian).startTime.add(_late));
      expect(_ice(plan).endTime, _ice(austrian).endTime.add(_late));
      // The walk goes with it, and the tram has left by then.
      final walk = plan.legs[plan.legs.indexOf(_ice(plan)) + 1];
      expect(walk.startTime, _ice(plan).endTime);
      expect(PlanBreak.of(plan)?.change?.departing?.displayName, '4');
    });

    test('never swap the ids, nor what is planned', () {
      final trip = running([austrian, german]);
      final ice = _ice(trip.main.itinerary);
      expect(ice.tripId, _ice(austrian).tripId);
      expect(ice.from.stopId, _ice(austrian).from.stopId);
      expect(ice.to.stopId, _ice(austrian).to.stopId);
      expect(ice.scheduledStartTime, _ice(austrian).scheduledStartTime);
      expect(trip.main.id, SavedTrip.idOf(austrian));
      expect(SavedTrip.idOf(trip.main.itinerary), SavedTrip.idOf(austrian));
      // Read back, it says the same.
      final again = SavedTrip.fromJson(trip.main.toJson()).itinerary;
      expect(_ice(again).tripId, _ice(austrian).tripId);
      expect(_ice(again).endTime, ice.endTime);
    });

    test('hold in the ways of the trip', () {
      final plans = _checkedTogether([german, austrian]);
      final trip = TripWays(plans, open: german, openAs: plans.first);
      final other = trip.all.firstWhere((way) => way.plan == plans.last);
      expect(_ice(other.itinerary).endTime, _ice(german).endTime);
      expect(_ice(other.itinerary).tripId, _ice(austrian).tripId);
    });

    test('hold for a part of what the live one rides', () {
      final late = busToGerman(late: _late);
      final plan = running([a, late]).main.itinerary;
      expect(_ice(plan).from.stopId, _ice(a).from.stopId);
      expect(_ice(plan).startTime, _ice(a).startTime.add(_late));
      expect(_ice(plan).endTime, _ice(a).endTime.add(_late));
    });

    test('go by the plan as last checked, not as an older screen has it', () {
      // Plan B was opened in the Mesh when its ICE was 11 minutes late, and has
      // been checked since: 3 minutes.
      final now = oneSearch(germanLate: const Duration(minutes: 3)).german;
      final plans = _checkedTogether([austrian, now]);
      final trip = TripWays(plans, open: german, openAs: plans.last);
      final other = trip.all.firstWhere((way) => way.plan == plans.first);
      expect(_ice(other.itinerary).endTime, _ice(now).endTime);
    });

    test('are not made up for a stop nobody reported', () {
      // Known from Südkreuz on, where Plan B has been on it since Hbf.
      final late = fexToAustrian(late: _late);
      final trip = TripGroup.fromTrips(_checkedTogether([late, b])).single;
      expect(trip.asItRuns.plans.last, same(trip.plans.last));
    });

    test('are those checked last, wherever they are shown', () {
      final at = DateTime.utc(2027, 1, 4, 8, 50);
      final third = oneSearch(germanLate: const Duration(minutes: 13)).german;
      final json = third.sourceJson!;
      _ice(third).sourceJson!['tripId'] = 'third-id';
      final [a, b, c] = plansOf([austrian, german, Itinerary.fromJson(json)]);
      // Plan B is checked first, and Plan C a minute later.
      final plans = [
        a.withLiveItinerary(a.itinerary, at: at),
        b.withLiveItinerary(b.itinerary, at: at),
        c.withLiveItinerary(
          c.itinerary,
          at: at.add(const Duration(minutes: 1)),
        ),
      ];
      final ends = _ice(third).endTime;
      final group = TripGroup.fromTrips(plans).single;
      Itinerary planA(TripWays trip) =>
          trip.all.firstWhere((way) => way.plan?.id == a.id).itinerary;

      expect(_ice(group.asItRuns.main.itinerary).endTime, ends);
      expect(_ice(planA(TripWays(plans))).endTime, ends);
      expect(
        _ice(planA(TripWays(plans, open: german, openAs: plans[1]))).endTime,
        ends,
      );
    });

    test('stay each its own where both have some', () {
      final both = oneSearch(
        austrianLate: const Duration(minutes: 10),
      ).austrian;
      final trip = running([both, german]);
      expect(trip.plans.map((plan) => _ice(plan.itinerary).endTime), [
        _ice(both).endTime,
        _ice(german).endTime,
      ]);
    });

    test('a trip with one id for each train stays as it is', () {
      final trip = TripGroup.fromTrips(plansOf([german])).single;
      expect(trip.asItRuns, same(trip));
      final two = TripGroup.fromTrips(_checkedTogether([b, german])).single;
      expect(two.asItRuns.plans, two.plans);
    });
  });

  testWidgets('its card draws it in full once', (tester) async {
    final (:german, :austrian) = oneSearch();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 760,
          child: SavedTripCard(
            group: TripGroup.fromTrips(plansOf([austrian, german])).single,
            now: _on(8, 0),
          ),
        ),
      ),
    );
    final rows = tester.widgetList<JourneyBarRow>(find.byType(JourneyBarRow));
    Iterable<String?> short(JourneyBarRow row) => [
      for (final placed in row.bars)
        if (row.look!.strips.contains(placed.bar.key))
          placed.bar.leg.displayName,
    ];
    expect(rows.map(short), [
      isEmpty,
      ['S3', 'ICE 91'],
    ]);
  });

  group('cancelled under one id and running under the other', () {
    // As RE1 52792 was on 30 December 2026: see `trips_two_timetables.json`.
    final german = oneSearch().german;
    final off = oneSearch(cancelled: true).austrian;

    test('it is drawn as both say, side by side', () {
      final graph = JourneyGraph.build([off, german]);
      final ices = [
        for (final ride in graph.rides)
          if (ride.leg.displayName == 'ICE 91') ride.leg.cancelled,
      ];
      expect(ices, unorderedEquals([true, false]));
    });

    test('neither takes on what the other says', () {
      final trip = TripGroup.fromTrips(
        _checkedTogether([off, german]),
      ).single.asItRuns;
      expect(trip.plans.map((plan) => _ice(plan.itinerary).cancelled), [
        true,
        false,
      ]);
    });

    test('the running one is still offered', () {
      final plans = plansOf([off, german]);
      final trip = TripWays(plans, open: off, openAs: plans.first);
      final working = plansThatStillWork(trip, now: _on(8, 30));
      expect(working.map((it) => it.plan.letter), ['B']);
    });

    test('renames no plan', () {
      expect(
        planNames([off, german]).map((name) => name!.text),
        planNames([oneSearch().austrian, german]).map((name) => name!.text),
      );
    });
  });
}
