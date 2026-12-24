import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/results_view.dart';
import 'package:transportia/models/routing_options.dart';
import 'package:transportia/models/routing_params.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/itinerary_list_screen.dart';
import 'package:transportia/services/transitous_geocode_service.dart';
import 'package:transportia/widgets/other_day_notice.dart';

import '../support/plan_fixtures.dart';

/// A Sunday and the Monday after it.
final _sunday = DateTime(2026, 12, 27, 9);
final _monday = DateTime(2026, 12, 28, 5, 12);

const _nothingOnSunday = 'No trips on Sun 27 Dec after 09:00';

/// A walk the whole way, which the planner offers for the minute asked.
Map<String, dynamic> _walkOnSunday() => {
  'duration': 1800,
  'startTime': _sunday.toUtc().toIso8601String(),
  'endTime': _sunday.add(const Duration(minutes: 30)).toUtc().toIso8601String(),
  'transfers': 0,
  'legs': [
    {
      'mode': 'WALK',
      'startTime': _sunday.toUtc().toIso8601String(),
      'endTime': _sunday
          .add(const Duration(minutes: 30))
          .toUtc()
          .toIso8601String(),
      'duration': 1800,
      'distance': 2000.0,
      'legGeometry': {'points': '', 'precision': 6, 'length': 0},
      'from': {'name': 'START', 'lat': 52.525, 'lon': 13.369},
      'to': {'name': 'END', 'lat': 52.521, 'lon': 13.413},
    },
  ],
};

void main() {
  /// What the planner answers: rides for the first page and an earlier one,
  /// and ways without any.
  late List<Map<String, dynamic>> found;
  late List<Map<String, dynamic>> earlier;
  late List<Map<String, dynamic>> direct;
  late bool fails;

  setUp(() {
    found = [];
    earlier = [];
    direct = [];
    fails = false;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient((request) async {
        if (fails || !request.url.path.endsWith('/plan')) {
          return http.Response('{}', 500);
        }
        final isEarlier = request.url.queryParameters.containsKey('pageCursor');
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'direct': isEarlier ? const [] : direct,
              'itineraries': isEarlier ? earlier : found,
              'nextPageCursor': 'LATER|1',
              'previousPageCursor': 'EARLIER|1',
            }),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
  });

  tearDown(() => TransitousClient.instance = TransitousClient());

  /// Not pumpAndSettle: a live result pulses for as long as it is on screen.
  Future<void> answer(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> pumpResults(
    WidgetTester tester, {
    ResultsView view = ResultsView.list,
    bool isArriveBy = false,
  }) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ChangeNotifierProvider<ThemeProvider>(
        create: (_) => ThemeProvider(),
        child: CupertinoApp(
          home: ItineraryListScreen(
            initialView: view,
            params: RoutingParams(
              from: TransitousLocationSuggestion.fromLatLon(
                const LatLng(52.525, 13.369),
              ),
              to: TransitousLocationSuggestion.fromLatLon(
                const LatLng(52.521, 13.413),
              ),
              time: TimeSelection(dateTime: _sunday, isArriveBy: isArriveBy),
              options: RoutingOptions.defaults,
            ),
          ),
        ),
      ),
    );
    await answer(tester);
  }

  for (final view in ResultsView.values) {
    testWidgets('no trips that day is said over the ${view.name}', (
      tester,
    ) async {
      found = [planItineraryJson(departure: _monday)];
      await pumpResults(tester, view: view);

      expect(find.text(_nothingOnSunday), findsOne);
      expect(
        find.text(
          'These results are for another day: the next trips leave on '
          'Mon 28 Dec.',
        ),
        findsOne,
      );
      // And on the trip itself.
      expect(find.text('Mon 28 Dec'), findsOne);
    });
  }

  testWidgets('a trip that day needs no notice', (tester) async {
    found = [
      planItineraryJson(departure: DateTime(2026, 12, 27, 23, 10)),
      planItineraryJson(departure: _monday, tripId: 'monday'),
    ];
    await pumpResults(tester);

    expect(find.byType(OtherDayNotice), findsNothing);
    expect(find.text('Sun 27 Dec'), findsOne);
    expect(find.text('Mon 28 Dec'), findsOne);
  });

  testWidgets('a walk the whole way is no trip that day', (tester) async {
    direct = [_walkOnSunday()];
    found = [planItineraryJson(departure: _monday)];
    await pumpResults(tester);

    expect(find.byType(ItineraryCard), findsNWidgets(2));
    expect(find.text(_nothingOnSunday), findsOne);
  });

  testWidgets('it stays when the morning’s trips are paged in', (tester) async {
    found = [planItineraryJson(departure: _monday)];
    earlier = [planItineraryJson(departure: DateTime(2026, 12, 27, 7))];
    await pumpResults(tester);
    await tester.tap(find.text('See previous'));
    await answer(tester);

    expect(find.byType(ItineraryCard), findsNWidgets(2));
    expect(find.text(_nothingOnSunday), findsOne);
  });

  testWidgets('a search by arrival goes by when trips arrive', (tester) async {
    found = [planItineraryJson(departure: DateTime(2026, 12, 26, 22))];
    await pumpResults(tester, isArriveBy: true);

    expect(find.text('No trips arrive on Sun 27 Dec by 09:00'), findsOne);
    expect(
      find.text(
        'These results are for another day: the last trips before then '
        'arrive on Sat 26 Dec.',
      ),
      findsOne,
    );
  });

  testWidgets('leaving the evening before to arrive that day is fine', (
    tester,
  ) async {
    found = [planItineraryJson(departure: DateTime(2026, 12, 26, 23, 50))];
    await pumpResults(tester, isArriveBy: true);

    expect(find.byType(OtherDayNotice), findsNothing);
    expect(find.text('Sat 26 – Sun 27 Dec'), findsOne);
  });

  testWidgets('no trips at all says for when', (tester) async {
    await pumpResults(tester);

    expect(find.text('No routes found.'), findsOne);
    expect(find.text('$_nothingOnSunday.'), findsOne);
  });

  testWidgets('a failed search does not claim there are none', (tester) async {
    fails = true;
    await pumpResults(tester);

    expect(find.text('No routes found.'), findsOne);
    expect(find.textContaining('Sun 27 Dec'), findsNothing);
  });
}
