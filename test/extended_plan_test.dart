import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oktoast/oktoast.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_journey.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/models/trip_group.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/providers/trip_task.dart';
import 'package:transportia/services/saved_trips_service.dart';
import 'package:transportia/utils/trip_match.dart' show TripEnd;
import 'package:transportia/widgets/save_trip_button.dart';

import 'support/fake_planner.dart';
import 'support/joined_trip_fixture.dart';
import 'support/journey_fixtures.dart';
import 'support/opened.dart';

/// Tomorrow: the save flow reads the real clock.
final _day = () {
  final t = DateTime.now().toUtc().add(const Duration(days: 1));
  return DateTime.utc(t.year, t.month, t.day);
}();

const _erfurt = FixturePlace('Erfurt Hbf', 50.9725, 11.038, stopId: 'e');

/// The tram stop in front of the station: the same place to a rider, and
/// another one to an id made of coordinates.
final _erfurtTram = FixturePlace(
  'Erfurt, Hauptbahnhof',
  _erfurt.lat + 60 / 111320,
  _erfurt.lon,
  stopId: 'e-tram',
);
const _dresden = FixturePlace('Dresden Hbf', 51.0403, 13.732, stopId: 'd');

Itinerary _ride(
  FixturePlace from,
  FixturePlace to,
  String tripId,
  int hour, [
  int minute = 0,
]) => journey(
  departure: _day.add(Duration(hours: hour, minutes: minute)),
  rides: [
    FixtureRide(from, to, tripId: tripId, length: const Duration(minutes: 75)),
  ],
);

/// Berlin → Leipzig, saved as Plans A and B.
final _a = _ride(berlin, leipzig, 'ice500', 9);
final _b = _ride(berlin, leipzig, 'ice510', 10);

/// On to Erfurt: A's way ends with a tram, which B gets in too late for;
/// B's own way is the ICE.
final _onByTram = _ride(leipzig, _erfurtTram, 'tram4', 10, 30);
final _onByIce = _ride(leipzig, _erfurt, 'ice700', 11, 30);

/// What came of the task [_save] last started.
late Future<SavedTrip?> _finished;

/// [button] on a screen that is part of [task].
Future<void> _pump(
  WidgetTester tester,
  SaveTripButton button,
  TripTask task,
) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    OKToast(
      child: ChangeNotifierProvider<ThemeProvider>(
        create: (_) => ThemeProvider(),
        child: const CupertinoApp(home: SizedBox.expand()),
      ),
    ),
  );
  _finished = tester
      .element(find.byType(SizedBox).first)
      .start(task, HostScreen(child: Center(child: button)));
  await tester.pumpAndSettle();
}

/// Taps the save button of [journey] on a results screen of [task].
Future<void> _save(
  WidgetTester tester,
  Itinerary journey,
  TripTask task,
) async {
  await _pump(tester, SaveTripButton(itinerary: journey), task);
  await tester.tap(find.byType(SaveTripButton));
  await tester.pumpAndSettle();
}

/// The toast is registered with oktoast for a day; run the clock past it.
Future<void> _letToastExpire(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 6));
  await tester.pump(const Duration(days: 2));
  await tester.pumpAndSettle();
}

/// What the Mesh's save button says for [journey].
Future<String> _labelOf(
  WidgetTester tester,
  Itinerary journey,
  TripTask task,
) async {
  await _pump(tester, SaveTripButton.labelled(itinerary: journey), task);
  return tester
      .widgetList<Text>(
        find.descendant(
          of: find.byType(SaveTripButton),
          matching: find.byType(Text),
        ),
      )
      .map((text) => text.data!)
      .last;
}

SavedJourney? _find(Itinerary journey) => SavedJourney.find(
  SavedTripsService.savedTripsListenable.value,
  SavedTrip.idOf(journey),
  journey,
);

TripGroup _trip() =>
    TripGroup.fromTrips(SavedTripsService.savedTripsListenable.value).single;

List<String?> _ridesOf(Itinerary journey) => [
  for (final leg in journey.legs)
    if (leg.isRide) leg.tripId,
];

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    SavedTripsService.savedTripsListenable.value = const [];
    TransitousClient.instance = plannerClient(
      [_a, _b, _onByTram, _onByIce],
      [_onByIce],
    );
  });
  tearDown(() => TransitousClient.instance = TransitousClient());

  Future<void> savePlans() async {
    final a = savedJourney(_a);
    await SavedTripsService.saveTrip(a);
    await SavedTripsService.saveTrip(savedJourney(_b), into: a.group);
  }

  /// Both plans taken on to Erfurt, by way of [_onByTram].
  Future<void> extendBoth(WidgetTester tester) async {
    await savePlans();
    await _save(
      tester,
      _onByTram,
      ExtendTrip(_trip().main, TripEnd.destination, everyPlan: true),
    );
    await _finished;
  }

  testWidgets('a plan that found its own way on is recognised by its own '
      'journey', (tester) async {
    await extendBoth(tester);
    await _letToastExpire(tester);
    final trip = _trip();
    expect(_ridesOf(trip.plans.last.itinerary), ['ice510', 'ice700']);

    for (final plan in trip.plans) {
      final found = _find(plan.itinerary);
      expect(found?.plan.letter, plan.letter);
      expect(found?.isWhole, isTrue);
      expect(
        await _labelOf(tester, plan.itinerary, AddPlan.to(trip.id)),
        'Plan ${plan.letter}',
      );
    }
  });

  testWidgets('the results the plans were saved from still show as saved, '
      'and the bookmark removes the whole plan, with Undo', (tester) async {
    await extendBoth(tester);
    await _letToastExpire(tester);
    final before = SavedTripsService.savedTripsListenable.value;

    for (final (result, letter) in [(_a, 'A'), (_b, 'B')]) {
      expect(_find(result)?.plan.letter, letter);
      expect(_find(result)?.isWhole, isFalse);
    }

    await _save(tester, _b, PlanTrip());
    expect(_trip().hasPlans, isFalse);
    expect(find.textContaining('Plan B to'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(
      [for (final t in SavedTripsService.savedTripsListenable.value) t.id],
      [for (final t in before) t.id],
    );
    await _letToastExpire(tester);
  });

  testWidgets('undone, the plans are the whole of what was saved again', (
    tester,
  ) async {
    await extendBoth(tester);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(_trip().plans, hasLength(2));
    for (final result in [_a, _b]) {
      expect(_find(result)?.isWhole, isTrue);
    }
    expect(_find(_onByTram), isNull);
    await _letToastExpire(tester);
  });

  testWidgets('a trip of its own taken further before it is saved knows the '
      'journey it started with', (tester) async {
    await _save(
      tester,
      _onByTram,
      ExtendTrip(savedJourney(_a), TripEnd.destination),
    );
    expect(_find(_a)?.isWhole, isFalse);
    expect(_find(_onByTram)?.isWhole, isFalse);
    expect(_find(_trip().main.itinerary)?.isWhole, isTrue);
    await _letToastExpire(tester);
  });

  testWidgets('taking the original further once its plan went on elsewhere '
      'is a trip of its own, not that plan going on from its end', (
    tester,
  ) async {
    final a = savedJourney(_a);
    await SavedTripsService.saveTrip(a);
    await _save(tester, _onByTram, ExtendTrip(a, TripEnd.destination));
    await _letToastExpire(tester);
    final extended = _trip().main;

    // The original, opened again from the recent trips.
    final toDresden = _ride(leipzig, _dresden, 're50', 11);
    await _save(
      tester,
      toDresden,
      ExtendTrip(savedJourney(_a), TripEnd.destination),
    );
    await _letToastExpire(tester);

    final trips = SavedTripsService.savedTripsListenable.value;
    expect(trips, hasLength(2));
    expect(trips.map((t) => t.id), contains(extended.id));
    expect(
      trips.map((t) => _ridesOf(t.itinerary)),
      contains(equals(['ice500', 're50'])),
    );
  });

  testWidgets('a plan branching off an extended one claims only what it '
      'rides of it, also once that one is removed', (tester) async {
    await SavedTripsService.saveTrip(savedJourney(_a));
    await _save(
      tester,
      _onByTram,
      ExtendTrip(_trip().main, TripEnd.destination),
    );
    await _letToastExpire(tester);
    // Off at Leipzig while the trip is under way: another plan.
    final toDresden = _ride(leipzig, _dresden, 're50', 11);
    await _save(tester, toDresden, PlanTrip());
    await tester.tap(find.text('Start with Plan A'));
    await tester.pumpAndSettle();
    await _letToastExpire(tester);

    expect(_find(toDresden)?.plan.letter, 'B');
    for (final result in [_a, _onByTram]) {
      expect(_find(result)?.plan.letter, 'A');
    }

    await SavedTripsService.removeTrip(_find(_a)!.plan.id);
    expect(_find(_onByTram), isNull);
    // Plan B goes to Leipzig by it too, and on to Dresden from there.
    expect(_find(_a)?.plan.toName, _dresden.name);
    expect(_find(toDresden), isNotNull);
  });

  testWidgets('taken further to where another plan already goes, the two '
      'are one plan, also where that one has an id of 1.0.6', (tester) async {
    await savePlans();
    final further = journey(
      departure: _b.startTime,
      rides: const [
        FixtureRide(
          berlin,
          leipzig,
          tripId: 'ice510',
          length: Duration(minutes: 75),
          changeAfter: Duration(minutes: 15),
        ),
        FixtureRide(
          leipzig,
          _erfurt,
          tripId: 'ice700',
          length: Duration(minutes: 75),
        ),
      ],
    );
    await SavedTripsService.saveTrip(
      SavedTrip.fromItinerary(
        itinerary: further,
        toLat: _erfurtTram.lat,
        toLon: _erfurtTram.lon,
        parts: [SavedTrip.idOf(further)!],
      ),
      into: _trip().id,
    );
    final planB = _trip().plans[1];

    await _save(tester, further, ExtendTrip(planB, TripEnd.destination));
    // Shown as saved already, so the tap took it out; put it back.
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    await _letToastExpire(tester);
    expect(_trip().plans, hasLength(3));

    await _save(tester, _onByIce, ExtendTrip(planB, TripEnd.destination));
    await _letToastExpire(tester);
    expect(_trip().plans, hasLength(2));
    expect(_find(further)?.isWhole, isTrue);
  });
}
