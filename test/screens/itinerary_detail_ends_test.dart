import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/itinerary_detail_screen.dart';
import 'package:transportia/services/saved_trips_service.dart';

import '../support/journey_fixtures.dart';

final _nine = DateTime.utc(2030, 6, 1, 9);

/// From a point on the street, which the planner calls START, to one it
/// calls END.
Itinerary _fromPointToPoint() => journey(
  departure: _nine,
  rides: const [FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's1')],
  start: hauptbahnhof.north(300, 'Somewhere'),
  end: alexanderplatz.north(300, 'Elsewhere'),
);

Future<void> _open(WidgetTester tester, ItineraryDetailScreen screen) async {
  tester.view.physicalSize = const Size(400, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ChangeNotifierProvider<ThemeProvider>(
      create: (_) => ThemeProvider(),
      child: CupertinoApp(home: screen),
    ),
  );
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    SavedTripsService.savedTripsListenable.value = const [];
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient(
        (_) async => throw http.ClientException('offline'),
      ),
    );
  });
  tearDown(() => TransitousClient.instance = TransitousClient());

  testWidgets('a search from and to My Location names its ends so, '
      'though it saves no name for them', (tester) async {
    final itinerary = _fromPointToPoint();
    expect(itinerary.legs.first.fromName, 'START');
    expect(itinerary.legs.last.toName, 'END');
    await _open(
      tester,
      ItineraryDetailScreen(
        itinerary: itinerary,
        fromLabel: 'My Location',
        toLabel: 'My Location',
        now: _nine.subtract(const Duration(hours: 1)),
      ),
    );

    expect(find.text('My Location'), findsNWidgets(2));
    expect(find.text('Start'), findsNothing);
    expect(find.text('Destination'), findsNothing);
  });

  testWidgets('from My Location there is no planning to get there; '
      'going further still is', (tester) async {
    // Starting at a station, as the rider stood there when searching.
    final itinerary = journey(
      departure: _nine,
      rides: const [FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's1')],
      start: hauptbahnhof.north(12, 'x'),
    );
    Future<void> open({required bool fromMyLocation}) => _open(
      tester,
      ItineraryDetailScreen(
        itinerary: itinerary,
        fromLabel: 'My Location',
        fromMyLocation: fromMyLocation,
        now: _nine.subtract(const Duration(hours: 1)),
      ),
    );

    await open(fromMyLocation: false);
    expect(find.bySemanticsLabel(RegExp('^Plan to get here')), findsOneWidget);

    await open(fromMyLocation: true);
    expect(find.bySemanticsLabel(RegExp('^Plan to get here')), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('^Plan to get further')),
      findsOneWidget,
    );
  });

  testWidgets('a name to save it under wins over the label', (tester) async {
    await _open(
      tester,
      ItineraryDetailScreen(
        itinerary: _fromPointToPoint(),
        fromName: 'Home',
        fromLabel: 'My Location',
        now: _nine.subtract(const Duration(hours: 1)),
      ),
    );

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('My Location'), findsNothing);
  });

  testWidgets('with nothing to name them, the ends are Start and '
      'Destination', (tester) async {
    await _open(
      tester,
      ItineraryDetailScreen(
        itinerary: _fromPointToPoint(),
        now: _nine.subtract(const Duration(hours: 1)),
      ),
    );

    expect(find.text('Start'), findsOneWidget);
    expect(find.text('Destination'), findsOneWidget);
  });
}
