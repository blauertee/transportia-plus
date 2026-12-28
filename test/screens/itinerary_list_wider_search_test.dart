import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/routing_options.dart';
import 'package:transportia/models/routing_params.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/itinerary_list_screen.dart';
import 'package:transportia/services/transitous_geocode_service.dart';
import 'package:transportia/widgets/skeletons/skeleton_list.dart';
import 'package:transportia/widgets/too_late_divider.dart';

import '../support/plan_fixtures.dart';

final _at = DateTime.utc(2026, 12, 4, 8);

/// A `/plan` answer holding [itineraries], with cursors to more.
String _plan(List<Map<String, dynamic>> itineraries) => jsonEncode({
  'direct': const [],
  'itineraries': itineraries,
  'nextPageCursor': 'LATER|1',
  'previousPageCursor': 'EARLIER|1',
});

/// Leaves soon, walks 21 min from the station: only the wider search has it.
Map<String, dynamic> _soonLongWalk() =>
    planItineraryJson(departure: _at, lastWalk: const Duration(minutes: 21));

/// Leaves in five hours, within the default 15 min.
Map<String, dynamic> _laterShortWalk() => planItineraryJson(
  departure: _at.add(const Duration(hours: 5)),
  routeName: 'RE1',
  tripId: 'trip-re1',
);

void main() {
  /// Every `/plan` query the screen sent, in order.
  late List<Map<String, String>> sent;

  /// The answers, by whether the query was the wider search.
  late FutureOr<String> Function() own;
  late FutureOr<String> Function() wider;

  bool isWider(Map<String, String> query) =>
      query['maxPostTransitTime'] == '3600';

  setUp(() {
    sent = [];
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient((request) async {
        if (!request.url.path.endsWith('/plan')) {
          return http.Response('{}', 500);
        }
        final query = request.url.queryParameters;
        sent.add(query);
        final body = await (isWider(query) ? wider() : own());
        return http.Response.bytes(
          utf8.encode(body),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
  });

  tearDown(() => TransitousClient.instance = TransitousClient());

  /// Lets the planner's answers land. Not pumpAndSettle: a live result
  /// pulses its radio icon for as long as it is on screen.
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
    RoutingOptions options = RoutingOptions.defaults,
    DateTime? arriveBy,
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
            params: RoutingParams(
              from: TransitousLocationSuggestion.fromLatLon(
                const LatLng(52.525, 13.369),
              ),
              to: TransitousLocationSuggestion.fromLatLon(
                const LatLng(52.521, 13.413),
              ),
              time: TimeSelection(
                dateTime: arriveBy ?? _at,
                isArriveBy: arriveBy != null,
              ),
              options: options,
            ),
          ),
        ),
      ),
    );
    await answer(tester);
  }

  group('nothing within the limits', () {
    testWidgets('shows what an hour finds, after asking for it', (
      tester,
    ) async {
      // MOTIS sometimes finds no stop near a point that has several a few
      // minutes away: the routes an hour finds then walk no further than
      // the limit allowed all along.
      own = () => _plan(const []);
      wider = () => _plan([planItineraryJson(departure: _at)]);
      await pumpResults(tester);

      expect(sent, hasLength(2));
      expect(isWider(sent.first), isFalse);
      expect(sent.last['maxPreTransitTime'], '3600');
      expect(sent.last['maxPostTransitTime'], '3600');
      expect(find.byType(ItineraryCard), findsOne);
      expect(find.text('No routes found.'), findsNothing);
      // None of them goes past the limit, so there is nothing to warn of.
      expect(find.textContaining('than you set'), findsNothing);
    });

    testWidgets('keeps the skeleton until the wider search answers', (
      tester,
    ) async {
      final later = Completer<String>();
      own = () => _plan(const []);
      wider = () => later.future;
      await pumpResults(tester);

      expect(sent, hasLength(2));
      expect(find.byType(SkeletonList), findsOne);
      expect(find.text('No routes found.'), findsNothing);

      later.complete(_plan([_soonLongWalk()]));
      await answer(tester);
      expect(find.byType(SkeletonList), findsNothing);
      expect(find.byType(ItineraryCard), findsOne);
    });

    testWidgets('says how far past the limit the routes go', (tester) async {
      own = () => _plan(const []);
      wider = () => _plan([_soonLongWalk()]);
      await pumpResults(tester);

      expect(find.text('Longer walk than you set'), findsOne);
      expect(
        find.text(
          'No stop is within 15 min on foot of your destination, so this '
          'route walks up to 21 min from the station.',
        ),
        findsOne,
      );
      expect(find.textContaining('Show'), findsNothing);
      // The warning says it for them all; no tag on each.
      expect(find.textContaining('over your limit'), findsNothing);
    });

    testWidgets('floats the warning over the graph until closed', (
      tester,
    ) async {
      own = () => _plan(const []);
      wider = () => _plan([_soonLongWalk()]);
      await pumpResults(tester);

      await tester.tap(find.text('Mesh'));
      await answer(tester);
      expect(find.text('Longer walk than you set'), findsOne);

      await tester.tap(find.bySemanticsLabel('Dismiss'));
      await answer(tester);
      expect(find.text('Longer walk than you set'), findsNothing);

      // Closed on the graph only: the list still says it.
      await tester.tap(find.text('List'));
      await answer(tester);
      expect(find.text('Longer walk than you set'), findsOne);
    });

    testWidgets('no routes found when an hour finds none either', (
      tester,
    ) async {
      own = () => _plan(const []);
      wider = () => _plan(const []);
      await pumpResults(tester);

      expect(sent, hasLength(2));
      expect(find.text('No routes found.'), findsOne);
      expect(find.textContaining('than you set'), findsNothing);
    });

    testWidgets('no wider search when the limits already reach an hour', (
      tester,
    ) async {
      // The rider's own query sends an hour too, which the planner here
      // tells apart from the rest by; both answers are empty.
      own = () => _plan(const []);
      wider = () => _plan(const []);
      await pumpResults(
        tester,
        options: const RoutingOptions(maxFirstMileTime: Duration(hours: 1)),
      );

      expect(sent, hasLength(1));
      expect(find.text('No routes found.'), findsOne);
    });
  });

  group('looking further for faster routes', () {
    const lookFurther = RoutingOptions(lookFurtherForFasterRoutes: true);

    testWidgets('off, one search only', (tester) async {
      own = () => _plan([_laterShortWalk()]);
      wider = () => _plan([_soonLongWalk()]);
      await pumpResults(tester);

      expect(sent, hasLength(1));
      expect(find.textContaining('sooner'), findsNothing);
    });

    testWidgets('on, offers the routes that arrive sooner', (tester) async {
      own = () => _plan([_laterShortWalk()]);
      wider = () => _plan([_soonLongWalk(), _laterShortWalk()]);
      await pumpResults(tester, options: lookFurther);

      expect(sent, hasLength(2));
      expect(find.text('Arrive 4h 42m sooner with a longer walk'), findsOne);
      expect(find.text('Show 1 faster route'), findsOne);
      expect(find.byType(ItineraryCard), findsOne);
    });

    testWidgets('Show adds them, tagged, and the offer goes', (tester) async {
      own = () => _plan([_laterShortWalk()]);
      wider = () => _plan([_soonLongWalk(), _laterShortWalk()]);
      await pumpResults(tester, options: lookFurther);

      await tester.tap(find.text('Show 1 faster route'));
      await answer(tester);

      expect(find.textContaining('sooner'), findsNothing);
      expect(find.byType(ItineraryCard), findsNWidgets(2));
      expect(find.text('21 min walk at the end · 6 over your limit'), findsOne);
      // Above the one within the limits: it leaves first.
      expect(
        tester.getTopLeft(find.text('RE7')).dy,
        lessThan(tester.getTopLeft(find.text('RE1')).dy),
      );

      // The graph has them too, and no offer.
      await tester.tap(find.text('Mesh'));
      await answer(tester);
      expect(find.textContaining('sooner'), findsNothing);
    });

    testWidgets('Show puts them on their side of what is too late', (
      tester,
    ) async {
      own = () => _plan([_laterShortWalk()]);
      wider = () => _plan([_soonLongWalk(), _laterShortWalk()]);
      // Before the one within the limits gets in, at 13:23.
      await pumpResults(
        tester,
        options: lookFurther,
        arriveBy: _at.add(const Duration(hours: 5, minutes: 10)),
      );
      await tester.tap(find.text('Show 1 faster route'));
      await answer(tester);

      final marker = tester.getTopLeft(find.byType(TooLateDivider)).dy;
      expect(tester.getTopLeft(find.text('RE7')).dy, lessThan(marker));
      expect(tester.getTopLeft(find.text('RE1')).dy, greaterThan(marker));
    });

    testWidgets('the offer floats over the graph, and Show works there', (
      tester,
    ) async {
      own = () => _plan([_laterShortWalk()]);
      wider = () => _plan([_soonLongWalk()]);
      await pumpResults(tester, options: lookFurther);

      await tester.tap(find.text('Mesh'));
      await answer(tester);
      expect(find.text('Show 1 faster route'), findsOne);

      await tester.tap(find.text('Show 1 faster route'));
      await answer(tester);
      expect(find.textContaining('sooner'), findsNothing);

      await tester.tap(find.text('List'));
      await answer(tester);
      expect(find.byType(ItineraryCard), findsNWidgets(2));
    });

    testWidgets('nothing offered when the wider search is no faster', (
      tester,
    ) async {
      own = () => _plan([_laterShortWalk()]);
      wider = () => _plan([_laterShortWalk()]);
      await pumpResults(tester, options: lookFurther);

      expect(sent, hasLength(2));
      expect(find.textContaining('sooner'), findsNothing);
    });

    testWidgets('a failed wider search leaves the rider\'s own results', (
      tester,
    ) async {
      own = () => _plan([_laterShortWalk()]);
      wider = () => throw const SocketException('offline');
      await pumpResults(tester, options: lookFurther);

      expect(find.byType(ItineraryCard), findsOne);
      expect(find.textContaining('sooner'), findsNothing);
    });

    testWidgets('a page more asks both searches', (tester) async {
      own = () => _plan([_laterShortWalk()]);
      wider = () => _plan([_soonLongWalk()]);
      await pumpResults(tester, options: lookFurther);
      sent.clear();

      await tester.scrollUntilVisible(find.text('Load more'), 200);
      await tester.tap(find.text('Load more'));
      await answer(tester);

      expect(sent, hasLength(2));
      expect(sent.map((q) => q['pageCursor']), everyElement('LATER|1'));
      expect(sent.where(isWider), hasLength(1));
    });
  });
}
