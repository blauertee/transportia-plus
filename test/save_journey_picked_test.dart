import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oktoast/oktoast.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/providers/trip_task.dart';
import 'package:transportia/screens/itinerary_list_screen.dart';
import 'package:transportia/services/saved_trips_service.dart';
import 'package:transportia/theme/ui_icons.dart';
import 'package:transportia/utils/time_utils.dart';
import 'package:transportia/widgets/plan_letter_tag.dart';
import 'package:transportia/widgets/save_trip_button.dart';

import 'support/fake_planner.dart';
import 'support/journey_fixtures.dart';
import 'support/leipzig_trip_fixture.dart';
import 'support/opened.dart';

final _day = DateTime.utc(2030, 6, 1);
final _now = DateTime.utc(2030, 6, 1, 6);

/// [child] on a screen that is part of a search.
Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(400, 860);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    OKToast(
      child: ChangeNotifierProvider<ThemeProvider>(
        create: (_) => ThemeProvider(),
        child: const CupertinoApp(home: SizedBox.expand()),
      ),
    ),
  );
  tester
      .element(find.byType(SizedBox).first)
      .start(PlanTrip(), HostScreen(child: Center(child: child)));
  // A card's live icon never settles.
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// Taps the bookmark of [journey] among the results of a search.
Future<void> _save(WidgetTester tester, Itinerary journey) async {
  await _pump(tester, SaveTripButton(itinerary: journey, now: _now));
  await tester.tap(find.byType(SaveTripButton));
  await tester.pumpAndSettle();
}

/// Picks [answer], and lets the planner answer where it is asked.
Future<void> _pick(WidgetTester tester, String answer) async {
  await tester.runAsync(() async {
    await tester.tap(find.text(answer));
    await Future<void>.delayed(const Duration(milliseconds: 200));
  });
  await tester.pumpAndSettle();
}

/// The toast is registered with oktoast for a day; run the clock past it.
Future<void> _letToastExpire(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 6));
  await tester.pump(const Duration(days: 2));
  await tester.pumpAndSettle();
}

List<SavedTrip> get _saved => SavedTripsService.savedTripsListenable.value;

SavedTrip get _planB => _saved.firstWhere((t) => t.letter == 'B');

List<String?> _ridesOf(SavedTrip trip) => [
  for (final leg in trip.itinerary.legs)
    if (leg.isRide) leg.tripId,
];

void main() {
  late SavedTrip planA;

  setUp(() async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    SavedTripsService.savedTripsListenable.value = const [];
    TransitousClient.instance = plannerClient();
    planA = savedJourney(planToAugustusplatz(_day));
    await SavedTripsService.saveTrip(planA);
  });
  tearDown(() => TransitousClient.instance = TransitousClient());

  // At Leipzig Hbf long before Plan A's tram leaves, and after it has. The
  // second leaves Berlin before Plan A's S-Bahn gets there, too.
  for (final (hour, minute, length) in const [
    (8, 29, Duration(minutes: 72)),
    (9, 20, Duration(minutes: 90)),
  ]) {
    testWidgets('leaving elsewhere at $hour:$minute for the same place, it '
        'becomes Plan B just as picked', (tester) async {
      final picked = iceToAugustusplatz(_day, hour, minute, length: length);
      final id = SavedTrip.idOf(picked);
      await _save(tester, picked);

      expect(find.text('Add to a saved trip?'), findsOneWidget);
      expect(find.textContaining('Plan A'), findsNothing);
      await _pick(tester, 'Add as Plan B');

      expect(_saved, hasLength(2));
      expect(_planB.group, planA.group);
      expect(_planB.id, id);
      expect(_planB.arrivalTime, picked.endTime);
      expect(_ridesOf(_planB), ['ice505']);
      expect(
        find.text('Added to your trip to Leipzig, Augustusplatz as Plan B'),
        findsOneWidget,
      );
      await _letToastExpire(tester);
    });
  }

  group('where both make sense, the dialog offers both', () {
    // From Berlin Hbf after Plan A's S5 has got there.
    final fromTheChange = iceToAugustusplatz(_day, 9, 45);
    // To Leipzig Hbf, where Plan A changes to the tram.
    final toTheChange = iceToLeipzigHbf(_day, 8, 29);

    void expectInOrder(WidgetTester tester, List<String> rows) {
      final tops = [
        for (final row in rows) tester.getTopLeft(find.text(row)).dy,
      ];
      expect(tops, [...tops]..sort());
    }

    testWidgets('leaving from the change, with Plan A up to it first', (
      tester,
    ) async {
      await _save(tester, fromTheChange);

      expect(find.text('Add as Plan B?'), findsOneWidget);
      expectInOrder(tester, [
        'Start with Plan A',
        'S5 ${formatTime(planA.departureTime, tz: null)} · 20m to change',
        'Only from Berlin Hauptbahnhof',
        'Plan B starts there',
        'Replace trip',
      ]);
      await _pick(tester, 'Start with Plan A');

      expect(_ridesOf(_planB), ['s5', 'ice505']);
      expect(_planB.itinerary.id, isNotNull);
      expect(
        find.text('Added as Plan B, with Plan A up to Berlin Hauptbahnhof'),
        findsOneWidget,
      );
      await _letToastExpire(tester);
    });

    testWidgets('or without it, as picked', (tester) async {
      await _save(tester, fromTheChange);
      await _pick(tester, 'Only from Berlin Hauptbahnhof');

      expect(_ridesOf(_planB), ['ice505']);
      await _letToastExpire(tester);
    });

    testWidgets('ending near the change, as picked first, or with Plan A '
        'from there on, and says so', (tester) async {
      await _save(tester, toTheChange);
      expectInOrder(tester, [
        'Only to Leipzig Hbf',
        'Plan B ends there',
        'Go on with Plan A',
        'Replace trip',
      ]);
      await _pick(tester, 'Go on with Plan A');

      expect(_ridesOf(_planB), ['ice505', 'tram11']);
      expect(_planB.itinerary.id, isNotNull);
      expect(
        find.text(
          'Added as Plan B, with Plan A from '
          'Leipzig, Hauptbahnhof (Tram/Bus) on',
        ),
        findsOneWidget,
      );
      await _letToastExpire(tester);
    });

    testWidgets('and replacing the trip does what the first row does', (
      tester,
    ) async {
      await _save(tester, fromTheChange);
      await _pick(tester, 'Replace trip');
      expect(_ridesOf(_saved.single), ['s5', 'ice505']);
      expect(_saved.single.group, planA.group);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      await _letToastExpire(tester);

      await tester.pumpWidget(const SizedBox.shrink());
      await _save(tester, toTheChange);
      await _pick(tester, 'Replace trip');
      expect(_ridesOf(_saved.single), ['ice505']);
      expect(_saved.single.group, planA.group);
      await _letToastExpire(tester);
    });
  });

  testWidgets('another trip leaving from the destination later does not hide '
      'the trip it is another way for', (tester) async {
    final onward = savedJourney(
      journey(
        departure: _day.add(const Duration(hours: 12)),
        rides: const [FixtureRide(augustusplatz, leipzigHbf, tripId: 'tram9')],
      ),
    );
    await SavedTripsService.saveTrip(onward);
    await _save(tester, iceToAugustusplatz(_day, 8, 29));

    expect(find.text('Add to a saved trip?'), findsOneWidget);
    await _pick(tester, 'Add as Plan B');
    expect(_saved.where((t) => t.group == planA.group), hasLength(2));
    await _letToastExpire(tester);
  });

  testWidgets('a plan by the same train that does not take a result to its '
      'end leaves it unmarked, to be saved', (tester) async {
    final picked = iceToAugustusplatz(_day, 8, 29);
    final joined = SavedTrip.fromItinerary(
      itinerary: journey(
        departure: picked.startTime,
        rides: const [
          FixtureRide(
            hauptbahnhof,
            leipzigHbf,
            tripId: 'ice505',
            length: Duration(minutes: 72),
            changeAfter: Duration(minutes: 66),
          ),
          FixtureRide(leipzigTram, augustusplatz, tripId: 'tram11'),
        ],
      ),
      parts: [SavedTrip.idOf(picked)!],
    );
    await SavedTripsService.saveTrip(joined, into: planA.group);

    await _pump(tester, ItineraryCard(itinerary: joined.itinerary));
    expect(find.byType(PlanLetterTag), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());

    await _pump(tester, ItineraryCard(itinerary: picked));
    expect(find.byType(PlanLetterTag), findsNothing);
    expect(find.byIcon(UiIcons.saved), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());

    await _save(tester, picked);
    await _pick(tester, 'Add as Plan C');
    expect(_saved.map((t) => t.letter).toSet(), {'A', 'B', 'C'});
    expect(_ridesOf(_saved.firstWhere((t) => t.letter == 'C')), ['ice505']);
    await _letToastExpire(tester);
  });
}
