import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:oktoast/oktoast.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/providers/trip_task.dart';
import 'package:transportia/services/saved_trips_service.dart';
import 'package:transportia/utils/trip_match.dart' show TripEnd;
import 'package:transportia/utils/trip_plan_summary.dart' show planTimes;
import 'package:transportia/widgets/save_trip_button.dart';

import 'support/opened.dart';

Itinerary _parsedItinerary(DateTime departure, {String tripId = 'trip-re7'}) {
  final arrival = departure.add(const Duration(minutes: 15));
  return Itinerary.fromJson(
    jsonDecode(
          jsonEncode({
            'duration': 900,
            'startTime': departure.toUtc().toIso8601String(),
            'endTime': arrival.toUtc().toIso8601String(),
            'transfers': 0,
            'legs': [
              {
                'mode': 'RAIL',
                'startTime': departure.toUtc().toIso8601String(),
                'endTime': arrival.toUtc().toIso8601String(),
                'duration': 900,
                'tripId': tripId,
                'displayName': 'RE7',
                'from': {'name': 'Hauptbahnhof', 'lat': 52.525, 'lon': 13.369},
                'to': {'name': 'Airport', 'lat': 52.366, 'lon': 13.503},
              },
            ],
          }),
        )
        as Map<String, dynamic>,
  );
}

/// Counts reads of the saved trips.
final class _CountingPreferences extends InMemorySharedPreferencesAsync {
  _CountingPreferences() : super.empty();

  int savedTripReads = 0;

  @override
  Future<String?> getString(String key, SharedPreferencesOptions options) {
    if (key == 'saved_trips') savedTripReads++;
    return super.getString(key, options);
  }
}

Future<void> _pump(WidgetTester tester, Widget child) {
  return tester.pumpWidget(
    OKToast(
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: Align(alignment: Alignment.topCenter, child: child),
        ),
      ),
    ),
  );
}

/// The confirmation toast is registered with oktoast for a day, and that
/// timer outlives the visual auto-close. Run the clock past it so the test
/// binding does not tear the tree down with a timer still pending.
Future<void> _letToastExpire(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await tester.pump(const Duration(days: 2));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // One fixed clock and departure, so every itinerary built here is the
  // *same* connection and therefore resolves to the same saved-trip id,
  // and the later one is on the same day whatever the time the test runs.
  final now = DateTime(2030, 6, 3, 8);
  final departure = now.add(const Duration(hours: 3));
  Itinerary itinerary() => _parsedItinerary(departure);

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    SavedTripsService.savedTripsListenable.value = const [];
  });

  testWidgets('saves and unsaves a connection', (tester) async {
    await _pump(tester, SaveTripButton(itinerary: itinerary(), now: now));
    await tester.pumpAndSettle();

    expect(find.byIcon(LucideIcons.bookmark), findsOneWidget);

    await tester.tap(find.byType(SaveTripButton));
    await tester.pumpAndSettle();
    await _letToastExpire(tester);

    expect(await SavedTripsService.getSavedTrips(), hasLength(1));
    expect(find.byIcon(LucideIcons.bookmarkCheck), findsOneWidget);

    await tester.tap(find.byType(SaveTripButton));
    await tester.pumpAndSettle();
    await _letToastExpire(tester);

    expect(await SavedTripsService.getSavedTrips(), isEmpty);
    expect(find.byIcon(LucideIcons.bookmark), findsOneWidget);
  });

  testWidgets('shows stored state on first build', (tester) async {
    await SavedTripsService.saveTrip(
      SavedTrip.fromItinerary(itinerary: itinerary()),
    );

    await _pump(tester, SaveTripButton(itinerary: itinerary(), now: now));
    await tester.pumpAndSettle();

    expect(find.byIcon(LucideIcons.bookmarkCheck), findsOneWidget);
  });

  group('a list of buttons', () {
    const count = 5;
    late _CountingPreferences prefs;

    Widget buttons() => Column(
      children: [
        for (var i = 0; i < count; i++)
          SaveTripButton(itinerary: itinerary(), now: now),
      ],
    );

    /// As on a fresh start: whatever is stored has not been read yet.
    void freshStart() {
      SavedTripsService.forgetLoaded();
      prefs.savedTripReads = 0;
    }

    setUp(() {
      prefs = _CountingPreferences();
      SharedPreferencesAsyncPlatform.instance = prefs;
    });

    testWidgets('reads the saved trips once', (tester) async {
      await SavedTripsService.saveTrip(
        SavedTrip.fromItinerary(itinerary: itinerary()),
      );
      freshStart();

      await _pump(tester, buttons());
      await tester.pumpAndSettle();

      expect(find.byIcon(LucideIcons.bookmarkCheck), findsNWidgets(count));
      expect(prefs.savedTripReads, 1);

      // Built again, as a list is on every search, they are still in memory.
      await _pump(tester, const SizedBox());
      await _pump(tester, buttons());
      await tester.pumpAndSettle();

      expect(find.byIcon(LucideIcons.bookmarkCheck), findsNWidgets(count));
      expect(prefs.savedTripReads, 1);
    });

    testWidgets('reads once when nothing is saved', (tester) async {
      freshStart();

      await _pump(tester, buttons());
      await tester.pumpAndSettle();

      expect(find.byIcon(LucideIcons.bookmark), findsNWidgets(count));
      expect(SavedTripsService.savedTripsListenable.value, isEmpty);
      expect(prefs.savedTripReads, 1);
    });

    testWidgets('a save or removal on one shows on all', (tester) async {
      freshStart();
      await _pump(tester, buttons());
      await tester.pumpAndSettle();

      await tester.tap(find.byType(SaveTripButton).first);
      await tester.pumpAndSettle();
      await _letToastExpire(tester);

      expect(find.byIcon(LucideIcons.bookmarkCheck), findsNWidgets(count));
      expect(await SavedTripsService.getSavedTrips(), hasLength(1));

      await tester.tap(find.byType(SaveTripButton).last);
      await tester.pumpAndSettle();
      await _letToastExpire(tester);

      expect(find.byIcon(LucideIcons.bookmark), findsNWidgets(count));
      expect(await SavedTripsService.getSavedTrips(), isEmpty);
    });
  });

  testWidgets('renders nothing for an itinerary that cannot be stored', (
    tester,
  ) async {
    final unsaveable = Itinerary(
      duration: 60,
      startTime: now,
      endTime: now.add(const Duration(minutes: 1)),
      transfers: 0,
      legs: const [],
    );

    await _pump(tester, SaveTripButton(itinerary: unsaveable));
    await tester.pumpAndSettle();

    expect(find.byIcon(LucideIcons.bookmark), findsNothing);
    expect(find.byIcon(LucideIcons.bookmarkCheck), findsNothing);
  });
  group('trips with plans', () {
    /// With a navigator, for the dialog, on a screen that is part of
    /// [task].
    Future<void> pumpApp(
      WidgetTester tester,
      Widget child, {
      TripTask? task,
    }) async {
      await tester.pumpWidget(
        const OKToast(child: CupertinoApp(home: SizedBox.expand())),
      );
      tester
          .element(find.byType(SizedBox).first)
          .start(task ?? PlanTrip(), HostScreen(child: Center(child: child)));
    }

    Itinerary other() => _parsedItinerary(
      departure.add(const Duration(hours: 1)),
      tripId: 'trip-other',
    );

    testWidgets('a save into the screen\'s trip becomes its next plan', (
      tester,
    ) async {
      final a = SavedTrip.fromItinerary(itinerary: itinerary());
      await SavedTripsService.saveTrip(a);
      await pumpApp(
        tester,
        SaveTripButton(itinerary: other(), now: now),
        task: AddPlan.to(a.group),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SaveTripButton));
      await tester.pumpAndSettle();

      expect(
        find.text('Added to your trip to Airport as Plan B'),
        findsOneWidget,
      );
      final stored = await SavedTripsService.getSavedTrips();
      expect(stored.map((t) => t.letter), ['A', 'B']);
      await _letToastExpire(tester);
    });

    testWidgets('the trip it is added to goes by Plan A\'s destination, or '
        'by its name, not by where the new plan goes', (tester) async {
      final a = SavedTrip.fromItinerary(itinerary: itinerary());
      Future<void> addPlan(String tripId) async {
        await pumpApp(
          tester,
          SaveTripButton(
            itinerary: _parsedItinerary(
              departure.add(const Duration(hours: 1)),
              tripId: tripId,
            ),
            toName: 'Leipzig Hbf',
            now: now,
          ),
          task: AddPlan.to(a.group),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(SaveTripButton));
        await tester.pumpAndSettle();
      }

      await SavedTripsService.saveTrip(a);
      await addPlan('trip-b');
      expect(
        find.text('Added to your trip to Airport as Plan B'),
        findsOneWidget,
      );
      await _letToastExpire(tester);

      await SavedTripsService.renameTrip(a.id, 'Holiday');
      await tester.pumpWidget(const SizedBox.shrink());
      await addPlan('trip-c');
      expect(
        find.text('Added to your trip to Holiday as Plan C'),
        findsOneWidget,
      );
      await _letToastExpire(tester);
    });

    testWidgets('a save like a saved trip asks; a new trip keeps it apart', (
      tester,
    ) async {
      await SavedTripsService.saveTrip(
        SavedTrip.fromItinerary(itinerary: itinerary()),
      );

      await pumpApp(tester, SaveTripButton(itinerary: other(), now: now));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SaveTripButton));
      await tester.pumpAndSettle();

      expect(find.text('Add to a saved trip?'), findsOneWidget);
      await tester.tap(find.text('A new trip'));
      await tester.pumpAndSettle();
      await _letToastExpire(tester);

      final stored = await SavedTripsService.getSavedTrips();
      expect(stored, hasLength(2));
      expect(stored.map((t) => t.group).toSet(), hasLength(2));
    });

    /// A journey like [itinerary] and [other], leaving between them.
    SavedTrip between() => SavedTrip.fromItinerary(
      itinerary: _parsedItinerary(
        departure.add(const Duration(minutes: 30)),
        tripId: 'trip-b',
      ),
    );

    testWidgets('or it takes the place of the trip, with Undo', (tester) async {
      final a = SavedTrip.fromItinerary(itinerary: itinerary());
      final c = SavedTrip.fromItinerary(itinerary: other());
      await SavedTripsService.saveTrip(a);
      await SavedTripsService.renameTrip(a.id, 'Holiday');
      final task = PlanTrip();

      await pumpApp(
        tester,
        SaveTripButton(itinerary: other(), now: now),
        task: task,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SaveTripButton));
      await tester.pumpAndSettle();

      expect(find.text('Add as Plan B'), findsOneWidget);
      expect(find.text('Instead of ${planTimes(a)}'), findsOneWidget);
      await tester.tap(find.text('Replace trip'));
      await tester.pumpAndSettle();

      expect(find.text('Replaced your trip to Holiday'), findsOneWidget);
      final stored = (await SavedTripsService.getSavedTrips()).single;
      expect(stored.id, c.id);
      expect(stored.group, a.group);
      expect(stored.label, 'Holiday');
      expect(stored.letter, isNull);
      expect(task.savesInto.value, a.group);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      final undone = (await SavedTripsService.getSavedTrips()).single;
      expect(undone.id, a.id);
      expect(undone.label, 'Holiday');
      // Nothing was decided any more: the next save asks again.
      expect(task.savesInto.value, isNull);
      await _letToastExpire(tester);
    });

    testWidgets('a trip with plans, or several trips, offer no replacing', (
      tester,
    ) async {
      final a = SavedTrip.fromItinerary(itinerary: itinerary());
      final b = between();
      await SavedTripsService.saveTrip(a);
      await SavedTripsService.saveTrip(b, into: a.group);

      await pumpApp(tester, SaveTripButton(itinerary: other(), now: now));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SaveTripButton));
      await tester.pumpAndSettle();
      expect(find.text('Add as Plan C'), findsOneWidget);
      expect(find.textContaining('Replace'), findsNothing);
      await tester.tap(find.text('Cancel, save nothing'));
      await tester.pumpAndSettle();

      // The same two as trips of their own.
      await SavedTripsService.moveTrip(b.id);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SaveTripButton));
      await tester.pumpAndSettle();
      expect(find.text('Add as Plan B'), findsNWidgets(2));
      expect(find.textContaining('Replace'), findsNothing);
      await tester.tap(find.text('Cancel, save nothing'));
      await tester.pumpAndSettle();
    });

    testWidgets('cancelling the question saves nothing', (tester) async {
      await SavedTripsService.saveTrip(
        SavedTrip.fromItinerary(itinerary: itinerary()),
      );

      await pumpApp(tester, SaveTripButton(itinerary: other(), now: now));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SaveTripButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel, save nothing'));
      await tester.pumpAndSettle();

      expect(await SavedTripsService.getSavedTrips(), hasLength(1));
    });

    testWidgets('removing a plan offers to undo it', (tester) async {
      final a = SavedTrip.fromItinerary(itinerary: itinerary());
      final b = SavedTrip.fromItinerary(itinerary: other());
      await SavedTripsService.saveTrip(a);
      await SavedTripsService.saveTrip(b, into: a.group);

      await pumpApp(tester, SaveTripButton(itinerary: other(), now: now));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SaveTripButton));
      await tester.pumpAndSettle();

      expect(find.text('Plan B removed'), findsOneWidget);
      expect(await SavedTripsService.getSavedTrips(), hasLength(1));

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      final stored = await SavedTripsService.getSavedTrips();
      expect(stored.map((t) => t.letter), ['A', 'B']);
      await _letToastExpire(tester);
    });

    testWidgets('a backup for an unsaved journey keeps both', (tester) async {
      final journey = SavedTrip.fromItinerary(itinerary: itinerary());
      await pumpApp(
        tester,
        SaveTripButton(itinerary: other(), now: now),
        task: AddPlan.asBackupFor(journey),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SaveTripButton));
      await tester.pumpAndSettle();

      final stored = await SavedTripsService.getSavedTrips();
      expect(
        {for (final t in stored) t.id: t.letter},
        {journey.id: 'A', SavedTrip.fromItinerary(itinerary: other()).id: 'B'},
      );
      await _letToastExpire(tester);
    });

    testWidgets('searched to go further, the bar says a save joins on', (
      tester,
    ) async {
      final journey = SavedTrip.fromItinerary(itinerary: itinerary());
      await pumpApp(
        tester,
        SaveTripButton.labelled(itinerary: itinerary(), now: now),
        task: ExtendTrip(journey, TripEnd.destination),
      );
      await tester.pumpAndSettle();

      expect(find.text('Add to trip'), findsOneWidget);
      expect(find.text('Save'), findsNothing);
    });

    testWidgets('the second save from the same results is Plan B', (
      tester,
    ) async {
      final task = PlanTrip();
      await pumpApp(
        tester,
        Column(
          children: [
            SaveTripButton(itinerary: itinerary(), now: now),
            SaveTripButton(itinerary: other(), now: now),
          ],
        ),
        task: task,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SaveTripButton).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SaveTripButton).last);
      await tester.pumpAndSettle();

      final stored = await SavedTripsService.getSavedTrips();
      expect(stored.map((t) => t.letter), ['A', 'B']);
      expect(task.savesInto.value, stored.first.group);
      await _letToastExpire(tester);
    });
  });
}
