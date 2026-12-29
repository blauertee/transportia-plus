import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/results_view.dart';
import 'package:transportia/models/route_field_kind.dart';
import 'package:transportia/models/routing_params.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/models/transitous/match.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/itinerary_detail_screen.dart';
import 'package:transportia/screens/itinerary_list_screen.dart';
import 'package:transportia/screens/search_card_screen.dart';
import 'package:transportia/services/place_zone_service.dart';
import 'package:transportia/services/transitous_geocode_service.dart';
import 'package:transportia/theme/journey_metrics.dart';
import 'package:transportia/widgets/date_label.dart';
import 'package:transportia/widgets/journey/journey_bars.dart';
import 'package:transportia/widgets/journey/journey_graph_view.dart';
import 'package:transportia/widgets/journey/line/clock_text.dart';
import 'package:transportia/widgets/time_text.dart';
import 'package:transportia/widgets/time_selection_overlay.dart';

import '../support/phone_zone.dart';
import '../support/zone_fixtures.dart';

String _fixture(String name) =>
    File('test/fixtures/transitous/$name.json').readAsStringSync();

/// Real answers of the planner from three other continents, on a phone in
/// Germany.
void main() {
  usePhoneZoneHere('Europe/Berlin');

  late String plan;
  late FutureOr<String> stopTimes;

  setUp(() {
    plan = '';
    stopTimes = _fixture('stoptimes_none');
    PlaceZoneService.forgetAsked();
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    http.Response answer(String body) => http.Response.bytes(
      utf8.encode(body),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient(
        (request) async => switch (request.url.pathSegments.last) {
          'plan' => answer(_fixture(plan)),
          'stoptimes' => answer(await stopTimes),
          _ => http.Response('{}', 500),
        },
      ),
    );
  });
  tearDown(() => TransitousClient.instance = TransitousClient());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(360, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<ThemeProvider>(
        create: (_) => ThemeProvider(),
        child: CupertinoApp(home: home),
      ),
    );
    await settle(tester);
  }

  TransitousLocationSuggestion place(String? tz) =>
      TransitousLocationSuggestion(
        id: 'x',
        name: 'Somewhere',
        lat: 1,
        lon: 1,
        type: 'PLACE',
        tz: tz,
      );

  Widget results(
    String from,
    DateTime leaving, {
    ResultsView view = ResultsView.list,
  }) => ItineraryListScreen(
    initialView: view,
    params: RoutingParams(
      from: place(from),
      to: place(from),
      time: TimeSelection(dateTime: leaving, isArriveBy: false),
    ),
  );

  Widget detail(Itinerary journey) => ItineraryDetailScreen(
    itinerary: journey,
    now: journey.startTime.subtract(const Duration(hours: 1)),
  );

  Finder inTimes(String text) =>
      find.descendant(of: find.byType(JourneyTime), matching: find.text(text));

  /// Every zone in the itinerary ends where its times do, and starts on screen.
  void expectInColumn(WidgetTester tester) {
    final line = JourneyMetrics.screenPadding + JourneyMetrics.timeColumn;
    final signs = find.descendant(
      of: find.byType(ClockZone),
      matching: find.byType(ZoneSign),
    );
    expect(signs, findsWidgets);
    for (final sign in signs.evaluate()) {
      final box = sign.renderObject! as RenderBox;
      final rect = MatrixUtils.transformRect(
        box.getTransformTo(null),
        Offset.zero & box.size,
      );
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(line));
    }
  }

  group('New York to Chicago, half the night and a zone further', () {
    final leaving = DateTime.utc(2026, 12, 29, 19);

    testWidgets('in the results', (tester) async {
      plan = 'plan_new_york_chicago';
      await pump(tester, results('America/New_York', leaving));

      expect(inTimes('15:40'), findsOne);
      expect(inTimes('10:12'), findsOne);
      expect(inTimes('GMT-5'), findsNWidgets(3));
      expect(inTimes('GMT-6'), findsNWidgets(3));
      expect(find.textContaining('19h 32m'), findsOne);
      expect(tester.takeException(), isNull);
    });

    testWidgets('in the Mesh', (tester) async {
      plan = 'plan_new_york_chicago';
      await pump(
        tester,
        results('America/New_York', leaving, view: ResultsView.graph),
      );
      final mesh = find.byType(JourneyGraphView);
      Finder at(String text) =>
          find.descendant(of: mesh, matching: find.text(text));
      expect(at('15:40'), findsWidgets);
      expect(at('GMT-5'), findsWidgets);
      expect(at('GMT-6'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('in the itinerary, over both days', (tester) async {
      await pump(tester, detail(newYorkToChicago()));

      expect(find.text('Tue 29 – Wed 30 Dec'), findsOne);
      expect(find.text('15:40'), findsWidgets);
      expect(find.text('10:12'), findsWidgets);
      expect(find.text('GMT-5'), findsWidgets);
      expect(find.text('GMT-6'), findsWidgets);
      expectInColumn(tester);
    });

    test('saved, each end keeps its own', () {
      final trip = SavedTrip.fromItinerary(itinerary: newYorkToChicago());
      expect(trip.departureTz, 'America/New_York');
      expect(trip.arrivalTz, 'America/Chicago');
    });
  });

  testWidgets('Los Angeles', (tester) async {
    await pump(tester, detail(losAngeles()));
    expect(find.text('09:08'), findsWidgets);
    expect(find.text('GMT-8'), findsWidgets);
    expectInColumn(tester);
  });

  testWidgets('Mumbai, half an hour off, in the widest sign there is', (
    tester,
  ) async {
    await pump(tester, detail(mumbai()));
    expect(find.text('11:50'), findsWidgets);
    expect(find.text('GMT+5:30'), findsWidgets);
    expectInColumn(tester);
    expect(tester.takeException(), isNull);
  });

  group('Tokyo, where it is tomorrow already', () {
    testWidgets('the days in the results are those there', (tester) async {
      // 23:55 and 00:05 in Tokyo; in Germany both on Tuesday afternoon.
      plan = 'plan_tokyo_midnight';
      await pump(
        tester,
        results('Asia/Tokyo', DateTime.utc(2026, 12, 29, 14, 50)),
      );
      expect(inTimes('23:55'), findsOne);
      expect(inTimes('00:05'), findsOne);
      expect(find.byType(DateLabel), findsNWidgets(2));
      expect(find.text('Tue 29 Dec'), findsOne);
      expect(find.text('Wed 30 Dec'), findsOne);
    });

    testWidgets('the days to pick from start with today there', (tester) async {
      // 17:00 on the 29th in Germany, 01:00 on the 30th in Tokyo.
      TimeSelection? picked;
      await pump(tester, const SizedBox.expand(key: ValueKey('home')));
      unawaited(
        tester
            .element(find.byKey(const ValueKey('home')))
            .open(
              TimeSelectionOverlay(
                currentSelection: TimeSelection.now(),
                startTz: 'Asia/Tokyo',
                endTz: 'Asia/Tokyo',
                now: DateTime.utc(2026, 12, 29, 16),
              ),
            )
            .then((it) => picked = it),
      );
      await tester.pumpAndSettle();

      expect(find.text('29 Dec'), findsNothing);
      expect(find.text('30 Dec'), findsOne);
      expect(find.text('GMT+9'), findsOne);
      await tester.tap(find.text('Tmrw'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      // 01:00 on the 31st there.
      expect(picked!.dateTime, DateTime.utc(2026, 12, 30, 16));
      expect(
        picked!.toDisplayString(
          tz: 'Asia/Tokyo',
          now: DateTime.utc(2026, 12, 29, 16),
        ),
        'Tomorrow 01:00 GMT+9',
      );
    });
  });

  group('a place in New York, which the geocoder names no zone for', () {
    final pennStation = TransitousLocationSuggestion.fromMatch(
      Match.fromJson(
        (jsonDecode(_fixture('geocode_new_york')) as List).first
            as Map<String, dynamic>,
      ),
    );
    late List<RoutingParams> searched;

    Future<void> openCard(WidgetTester tester) async {
      searched = [];
      await pump(tester, const SizedBox.expand(key: ValueKey('home')));
      unawaited(
        tester
            .element(find.byKey(const ValueKey('home')))
            .open(
              SearchCardScreen(
                fixedEnd: RouteFieldKind.from,
                params: RoutingParams(
                  from: pennStation,
                  to: place('America/Chicago'),
                  // 11:30 by the phone, on a day far from today.
                  time: TimeSelection(
                    dateTime: DateTime.utc(2030, 1, 15, 10, 30),
                    isArriveBy: false,
                  ),
                ),
              ),
            )
            .then((it) => searched.add(it!)),
      );
      await settle(tester);
    }

    testWidgets('gets its sign when it is known, and keeps the digits', (
      tester,
    ) async {
      final answer = Completer<String>();
      stopTimes = answer.future;
      await openCard(tester);
      expect(find.text('Leave Tue 15 Jan 11:30'), findsOne);

      answer.complete(_fixture('stoptimes_new_york'));
      await settle(tester);
      expect(find.text('Leave Tue 15 Jan 11:30 GMT-5'), findsOne);
    });

    testWidgets('is searched at the right moment, also when that is still on '
        'its way', (tester) async {
      final answer = Completer<String>();
      stopTimes = answer.future;
      await openCard(tester);
      await tester.tap(find.text('Search'));
      await tester.pump();
      expect(searched, isEmpty);

      answer.complete(_fixture('stoptimes_new_york'));
      await settle(tester);
      expect(searched.single.time.dateTime, DateTime.utc(2030, 1, 15, 16, 30));
    });
  });
}
