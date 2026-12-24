import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oktoast/oktoast.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/saved_trips_screen.dart';
import 'package:transportia/services/saved_trips_service.dart';
import 'package:transportia/widgets/saved_trip_card.dart';

SavedTrip _trip({required DateTime departure, required String to}) {
  final arrival = departure.add(const Duration(minutes: 15));
  final json =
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
                  'tripId': 'trip-$to',
                  'displayName': 'RE7',
                  'from': {
                    'name': 'Hauptbahnhof',
                    'lat': 52.525,
                    'lon': 13.369,
                  },
                  'to': {'name': to, 'lat': 52.366, 'lon': 13.503},
                },
              ],
            }),
          )
          as Map<String, dynamic>;
  return SavedTrip.fromItinerary(itinerary: Itinerary.fromJson(json));
}

Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ChangeNotifierProvider<ThemeProvider>(
      create: (_) => ThemeProvider(),
      child: OKToast(
        child: WidgetsApp(
          color: const Color(0xFF000000),
          onGenerateRoute: (settings) => PageRouteBuilder<void>(
            settings: settings,
            pageBuilder: (_, _, _) => const SavedTripsScreen(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    SavedTripsService.savedTripsListenable.value = const [];
  });

  testWidgets('invites the user to save something when the list is empty', (
    tester,
  ) async {
    await _pump(tester);

    expect(find.text('No saved trips yet'), findsOneWidget);
    expect(find.byType(SavedTripCard), findsNothing);
  });

  testWidgets('hides past trips until asked for, and again', (tester) async {
    await SavedTripsService.saveTrip(
      _trip(
        departure: DateTime.now().add(const Duration(days: 1)),
        to: 'Airport',
      ),
    );
    await SavedTripsService.saveTrip(
      _trip(
        departure: DateTime.now().subtract(const Duration(days: 1)),
        to: 'Ostkreuz',
      ),
    );

    await _pump(tester);

    expect(find.text('UPCOMING'), findsOneWidget);
    expect(find.text('PAST'), findsNothing);
    expect(find.text('Airport'), findsOneWidget);
    expect(find.text('Ostkreuz'), findsNothing);

    await tester.tap(find.text('Show past trips'));
    await tester.pumpAndSettle();

    expect(find.text('UPCOMING'), findsOneWidget);
    expect(find.text('PAST'), findsOneWidget);
    expect(find.text('Ostkreuz'), findsOneWidget);

    await tester.tap(find.text('Hide past trips'));
    await tester.pumpAndSettle();

    expect(find.text('Show past trips'), findsOneWidget);
    expect(find.text('Ostkreuz'), findsNothing);
  });

  testWidgets('with only past trips, says nothing is ahead and offers them', (
    tester,
  ) async {
    await SavedTripsService.saveTrip(
      _trip(
        departure: DateTime.now().subtract(const Duration(days: 1)),
        to: 'Ostkreuz',
      ),
    );

    await _pump(tester);

    expect(find.text('No upcoming trips'), findsOneWidget);
    expect(find.byType(SavedTripCard), findsNothing);
    // Nothing on screen to tap or hold.
    expect(find.textContaining('Tap a trip to open it'), findsNothing);

    await tester.tap(find.text('Show past trips'));
    await tester.pumpAndSettle();

    expect(find.byType(SavedTripCard), findsOneWidget);
    expect(find.textContaining('Tap a trip to open it'), findsOneWidget);
  });

  testWidgets('offers no past trips when everything is still ahead', (
    tester,
  ) async {
    await SavedTripsService.saveTrip(
      _trip(
        departure: DateTime.now().add(const Duration(days: 1)),
        to: 'Airport',
      ),
    );

    await _pump(tester);

    expect(find.text('UPCOMING'), findsOneWidget);
    expect(find.text('PAST'), findsNothing);
    expect(find.text('Show past trips'), findsNothing);
  });

  testWidgets('drops trips that finished long ago', (tester) async {
    await SavedTripsService.saveTrip(
      _trip(
        departure: DateTime.now().subtract(const Duration(days: 60)),
        to: 'Ostkreuz',
      ),
    );

    await _pump(tester);

    expect(find.text('No saved trips yet'), findsOneWidget);
    expect(await SavedTripsService.getSavedTrips(), isEmpty);
  });
  testWidgets('a trip with plans is one card: Plan A, then the others', (
    tester,
  ) async {
    final departure = DateTime.now().add(const Duration(days: 1));
    final a = _trip(departure: departure, to: 'Airport');
    final b = _trip(
      departure: departure.add(const Duration(hours: 1)),
      to: 'Airport ',
    );
    await SavedTripsService.saveTrip(a);
    await SavedTripsService.saveTrip(b, into: a.group);

    await _pump(tester);

    expect(find.byType(SavedTripCard), findsOneWidget);
    // A row each, Plan A's first.
    expect(find.text('A'), findsOneWidget);
    expect(find.text('B'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('B')).dy,
      greaterThan(tester.getTopLeft(find.text('A')).dy),
    );
    expect(find.bySemanticsLabel('View in Mesh'), findsOneWidget);
  });

  testWidgets('dragging a plan to the top stores it as Plan A', (tester) async {
    final departure = DateTime.now().add(const Duration(days: 1));
    final a = _trip(departure: departure, to: 'Airport');
    final b = _trip(
      departure: departure.add(const Duration(hours: 1)),
      to: 'Airport ',
    );
    await SavedTripsService.saveTrip(a);
    await SavedTripsService.saveTrip(b, into: a.group);
    await _pump(tester);
    expect(find.textContaining('drag it to change the order'), findsOneWidget);

    final from = tester.getCenter(find.text('B'));
    final way = tester.getCenter(find.text('A')) - from;
    final gesture = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 450));
    for (var i = 1; i <= 12; i++) {
      await gesture.moveTo(from + way * (i / 10));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      {
        for (final trip in await SavedTripsService.getSavedTrips())
          trip.id: trip.letter,
      },
      {a.id: 'B', b.id: 'A'},
    );
    expect(find.text('Plan B is now Plan A'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(
      {
        for (final trip in await SavedTripsService.getSavedTrips())
          trip.id: trip.letter,
      },
      {a.id: 'A', b.id: 'B'},
    );
    // The toast package keeps a timer of a day for each toast.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(days: 1));
  });

  testWidgets('dragging a plan to the bin removes it, and Undo brings it '
      'back', (tester) async {
    final departure = DateTime.now().add(const Duration(days: 1));
    final a = _trip(departure: departure, to: 'Airport');
    final b = _trip(
      departure: departure.add(const Duration(hours: 1)),
      to: 'Airport ',
    );
    await SavedTripsService.saveTrip(a);
    await SavedTripsService.saveTrip(b, into: a.group);
    await _pump(tester);

    final gesture = await tester.startGesture(tester.getCenter(find.text('A')));
    await tester.pump(const Duration(milliseconds: 450));
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(find.text('Drag here to remove')));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    // B is a trip of its own now.
    final left = (await SavedTripsService.getSavedTrips()).single;
    expect((left.id, left.letter), (b.id, null));
    expect(find.byType(SavedTripCard), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(await SavedTripsService.getSavedTrips(), hasLength(2));
    expect(find.text('B'), findsOneWidget);
    // The toast package keeps a timer of a day for each toast.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(days: 1));
  });
}
