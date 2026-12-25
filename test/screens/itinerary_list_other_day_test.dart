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
import 'package:transportia/utils/time_utils.dart';
import 'package:transportia/widgets/date_label.dart';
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
  /// What the planner answers: rides for the first page, an earlier and a
  /// later one, and ways without any.
  late List<Map<String, dynamic>> found;
  late List<Map<String, dynamic>> earlier;
  late List<Map<String, dynamic>> later;
  late List<Map<String, dynamic>> direct;
  late bool fails;

  setUp(() {
    found = [];
    earlier = [];
    later = [];
    direct = [];
    fails = false;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient((request) async {
        if (fails || !request.url.path.endsWith('/plan')) {
          return http.Response('{}', 500);
        }
        final cursor = request.url.queryParameters['pageCursor'];
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'direct': cursor == null ? direct : const [],
              'itineraries': switch (cursor) {
                null => found,
                'EARLIER|1' => earlier,
                _ => later,
              },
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
      // And over the trips themselves, or under the Mesh.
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

  testWidgets('the list drops it with the results it is about, once a ride is '
      'locked', (tester) async {
    found = [planItineraryJson(departure: _monday)];
    await pumpResults(tester, view: ResultsView.graph);
    // The Mesh keeps showing the results when the lock's search fails, the
    // list does not.
    fails = true;
    await tester.tap(find.text('RE7'));
    await answer(tester);
    await tester.tap(find.textContaining('Ways to catch'));
    await answer(tester);
    await answer(tester);
    expect(find.text(_nothingOnSunday), findsOne);

    // The test font is twice as wide as a real one, and the list names the
    // place the search is from by its coordinates.
    tester.view.physicalSize = const Size(800, 900);
    await tester.tap(find.text('List'));
    await answer(tester);

    expect(find.textContaining('Ways to catch RE7'), findsWidgets);
    expect(find.byType(ItineraryCard), findsNothing);
    expect(find.byType(OtherDayNotice), findsNothing);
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
    expect(find.text('Sat 26 Dec'), findsOne);
  });

  group('the day dividers', () {
    Map<String, dynamic> leaving(DateTime at) =>
        planItineraryJson(departure: at, tripId: 'trip-$at');

    /// The list from the top: each day's divider, and each trip by the time
    /// it leaves.
    List<String> listed(WidgetTester tester) {
      final rows = <(double, String)>[
        for (final divider in find.byType(DateLabel).evaluate())
          (
            tester.getTopLeft(find.byWidget(divider.widget)).dy,
            formatDate((divider.widget as DateLabel).start),
          ),
        for (final card in find.byType(ItineraryCard).evaluate())
          (
            tester.getTopLeft(find.byWidget(card.widget)).dy,
            formatTime((card.widget as ItineraryCard).itinerary.startTime),
          ),
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      return [for (final (_, text) in rows) text];
    }

    /// Everything listed, laid out from the top.
    Future<List<String>> fromTheTop(WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 2400);
      await tester.pump();
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      position.jumpTo(position.minScrollExtent);
      await tester.pump();
      return listed(tester);
    }

    testWidgets('open the list, and part it at midnight', (tester) async {
      found = [
        leaving(DateTime(2026, 12, 27, 9, 10)),
        leaving(DateTime(2026, 12, 27, 23, 59)),
        leaving(DateTime(2026, 12, 28)),
        leaving(DateTime(2026, 12, 28, 5)),
      ];
      await pumpResults(tester);

      expect(await fromTheTop(tester), [
        'Sun 27 Dec',
        '09:10',
        '23:59',
        'Mon 28 Dec',
        '00:00',
        '05:00',
      ]);
      // The cards leave the day to them.
      expect(
        find.descendant(
          of: find.byType(ItineraryCard),
          matching: find.textContaining('Dec'),
        ),
        findsNothing,
      );
    });

    testWidgets('move up with earlier trips of the same day', (tester) async {
      found = [leaving(DateTime(2026, 12, 27, 9, 10))];
      earlier = [
        leaving(DateTime(2026, 12, 26, 22)),
        leaving(DateTime(2026, 12, 27, 7)),
        leaving(DateTime(2026, 12, 27, 8)),
      ];
      await pumpResults(tester);
      final before = tester.getTopLeft(find.byType(ItineraryCard)).dy;
      await tester.tap(find.text('See previous'));
      await answer(tester);

      // What was on screen stays where it is, though the divider over it
      // has gone.
      final card = find.byWidgetPredicate(
        (widget) =>
            widget is ItineraryCard &&
            formatTime(widget.itinerary.startTime) == '09:10',
      );
      expect(tester.getTopLeft(card).dy, before);
      expect(await fromTheTop(tester), [
        'Sat 26 Dec',
        '22:00',
        'Sun 27 Dec',
        '07:00',
        '08:00',
        '09:10',
      ]);
    });

    testWidgets('stay where earlier trips are of the day before', (
      tester,
    ) async {
      found = [leaving(DateTime(2026, 12, 27, 9, 10))];
      earlier = [leaving(DateTime(2026, 12, 26, 22))];
      await pumpResults(tester);
      await tester.tap(find.text('See previous'));
      await answer(tester);

      expect(await fromTheTop(tester), [
        'Sat 26 Dec',
        '22:00',
        'Sun 27 Dec',
        '09:10',
      ]);
    });

    testWidgets('part later trips only where a day starts', (tester) async {
      found = [leaving(DateTime(2026, 12, 27, 9, 10))];
      later = [
        leaving(DateTime(2026, 12, 27, 10)),
        leaving(DateTime(2026, 12, 28, 5)),
      ];
      await pumpResults(tester);
      await tester.tap(find.text('Load more'));
      await answer(tester);

      expect(await fromTheTop(tester), [
        'Sun 27 Dec',
        '09:10',
        '10:00',
        'Mon 28 Dec',
        '05:00',
      ]);
    });

    testWidgets('give the day to leave in a search by arrival', (tester) async {
      found = [
        // Gets in on Sunday, as the one after midnight does.
        leaving(DateTime(2026, 12, 26, 23, 50)),
        leaving(DateTime(2026, 12, 27, 0, 10)),
      ];
      await pumpResults(tester, isArriveBy: true);

      expect(await fromTheTop(tester), [
        'Sat 26 Dec',
        '23:50',
        'Sun 27 Dec',
        '00:10',
      ]);
    });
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
