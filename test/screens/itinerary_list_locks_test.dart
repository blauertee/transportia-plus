import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/itinerary_response.dart';
import 'package:transportia/models/results_view.dart';
import 'package:transportia/models/routing_options.dart';
import 'package:transportia/models/routing_params.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/models/transitous/itinerary_id.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/itinerary_detail_screen.dart';
import 'package:transportia/screens/itinerary_list_screen.dart';
import 'package:transportia/services/transitous_geocode_service.dart';
import 'package:transportia/utils/journey_graph.dart';
import 'package:transportia/widgets/bidirectional_paged_list.dart';
import 'package:transportia/widgets/date_label.dart';
import 'package:transportia/widgets/journey/catch_from_sheet.dart';
import 'package:transportia/widgets/journey/journey_graph_view.dart';
import 'package:transportia/widgets/skeletons/skeleton_list.dart';
import 'package:transportia/widgets/too_late_divider.dart';

import '../support/fake_planner.dart';
import '../support/trip_ways_fixture.dart';

String _fixture(String name) =>
    File('test/fixtures/transitous/$name.json').readAsStringSync();

void main() {
  final plan = _fixture('plan_journey_graph');
  final onward = _fixture('plan_journey_graph_onward');
  // Parsed here for the lock; the screen gets its own from the client.
  final results = ItineraryResponse.fromJson(
    jsonDecode(plan) as Map<String, dynamic>,
  ).itineraries;
  final viaIngolstadt = results.firstWhere(
    (it) => it.legs.any((leg) => leg.displayName == 'ICE 1009'),
  );
  final ice1009 = viaIngolstadt.legs.firstWhere(
    (leg) => leg.displayName == 'ICE 1009',
  );

  // Plans the journeys joined at Ingolstadt whole.
  final planner = plannerOf([
    viaIngolstadt,
    ...ItineraryResponse.fromJson(
      jsonDecode(onward) as Map<String, dynamic>,
    ).itineraries,
  ]);

  /// The `fromPlace` of every search the screen sent.
  late List<String> from;

  /// The `via` of every search sent, null for one with none.
  late List<String?> vias;

  /// The `pageCursor` of every search for another page.
  late List<String> cursors;

  /// What the search itself finds.
  late String own;

  /// What a search for ways to a ride finds: one that ends at a stop.
  late List<Itinerary> waysTo;

  /// What a search with something locked waits for, and whether it fails.
  Completer<void>? held;
  late bool isUnreachable;

  setUp(() {
    from = [];
    vias = [];
    cursors = [];
    own = plan;
    waysTo = [];
    held = null;
    isUnreachable = false;
    // A search from a stop is the one going on from a locked ride.
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('refresh-itinerary')) {
          final asked = ItineraryId.fromJson(
            (jsonDecode(request.body) as Map)['id'] as Map<String, dynamic>,
          );
          final planned = await planner(asked, viaIngolstadt);
          return http.Response.bytes(
            utf8.encode(jsonEncode(planned.sourceJson)),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (!request.url.path.endsWith('/plan')) {
          return http.Response('{}', 500);
        }
        final place = request.url.queryParameters['fromPlace']!;
        from.add(place);
        vias.add(request.url.queryParameters['via']);
        if (request.url.queryParameters['pageCursor'] case final cursor?) {
          cursors.add(cursor);
        }
        final fromStop = !place.contains(',');
        final query = request.url.queryParameters;
        if (fromStop || (query['via'] ?? '').isNotEmpty) {
          await held?.future;
          if (isUnreachable) throw http.ClientException('offline');
        }
        final toStop = !query['toPlace']!.contains(',');
        final ways = {
          'itineraries': [for (final way in waysTo) way.sourceJson],
        };
        return http.Response.bytes(
          utf8.encode(
            toStop
                ? jsonEncode(ways)
                : fromStop
                ? onward
                : own,
          ),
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

  /// The results of the search, the ways on from [lock] or those to
  /// [catching].
  Future<void> pumpResults(
    WidgetTester tester, {
    RideLock? lock,
    RideLock? catching,
    ResultsView? view,
    DateTime? arriveBy,
    RoutingOptions? options,
  }) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final origin = viaIngolstadt.legs.first.from;
    final destination = viaIngolstadt.legs.last.to;
    await tester.pumpWidget(
      ChangeNotifierProvider<ThemeProvider>(
        create: (_) => ThemeProvider(),
        child: const CupertinoApp(home: Text('Home')),
      ),
    );
    // Over a home screen, so there is somewhere to go back to.
    unawaited(
      tester
          .element(find.text('Home'))
          .open(
            ItineraryListScreen(
              params: RoutingParams(
                from: TransitousLocationSuggestion(
                  id: 'from',
                  name: 'Wildau',
                  lat: origin.lat,
                  lon: origin.lon,
                  type: 'PLACE',
                ),
                to: TransitousLocationSuggestion(
                  id: 'to',
                  name: 'Destination',
                  lat: destination.lat,
                  lon: destination.lon,
                  type: 'PLACE',
                ),
                time: TimeSelection(
                  dateTime: arriveBy ?? viaIngolstadt.startTime,
                  isArriveBy: arriveBy != null,
                ),
                options: options,
              ),
              lockedUpTo: lock,
              catching: catching,
              initialView: view,
            ),
          ),
    );
    await tester.pump();
    await answer(tester);
  }

  Future<void> pumpLocked(WidgetTester tester, {ResultsView? view}) =>
      pumpResults(tester, lock: RideLock(viaIngolstadt, ice1009), view: view);

  /// The bar of the ride called [name] in the Mesh.
  Finder rideBar(String name) => find.byWidgetPredicate(
    (widget) =>
        widget.runtimeType.toString() == '_RideBar' &&
        ((widget as dynamic).ride as GraphRide).leg.displayName == name,
  );

  /// Backups from ICE 1009, asked for in the Mesh of a search's results.
  Future<void> lockInMesh(WidgetTester tester) async {
    await pumpResults(tester, view: ResultsView.graph);
    // The first tap selects the journey it is on, the second is on the ride.
    for (var i = 0; i < 2; i++) {
      await tester.tap(rideBar('ICE 1009'));
      await answer(tester);
    }
    await tester.tap(find.textContaining('Backup from'));
    // The search starts once the sheet has closed.
    await answer(tester);
    await answer(tester);
  }

  testWidgets('a journey locked in advance shows what goes on from there', (
    tester,
  ) async {
    await pumpLocked(tester);

    expect(find.text('Backups from Ingolstadt Hbf'), findsOne);
    expect(from.where((place) => !place.contains(',')), isNotEmpty);
    // Every result starts with the fixed part.
    expect(rideBar('ICE 1009'), findsOne);
    expect(rideBar('ICE 1507'), findsNothing);
  });

  testWidgets('it is the Mesh alone, even with the list asked for', (
    tester,
  ) async {
    await pumpLocked(tester, view: ResultsView.list);

    expect(find.byType(ResultsViewTabs), findsNothing);
    expect(find.byType(JourneyGraphView), findsOne);

    // Taking the lock off shows other ways, still in the Mesh.
    await tester.tap(find.byIcon(LucideIcons.x));
    await answer(tester);
    expect(rideBar('ICE 1507'), findsOne);
    expect(find.byType(ResultsViewTabs), findsNothing);
  });

  testWidgets('ways to catch a ride are the Mesh alone too', (tester) async {
    await pumpResults(tester, catching: RideLock(viaIngolstadt, ice1009));

    expect(find.byType(ResultsViewTabs), findsNothing);
    expect(find.byType(JourneyGraphView), findsOne);
  });

  testWidgets('a search shows both, and the list has the same lock', (
    tester,
  ) async {
    await lockInMesh(tester);
    expect(find.text('Backups from Ingolstadt Hbf'), findsOne);

    await tester.tap(find.text('List'));
    await answer(tester);

    expect(find.text('Backups from Ingolstadt Hbf.'), findsOne);
    // Every result listed starts with the fixed part, its train named in
    // full or by its number.
    expect(find.textContaining('1009'), findsWidgets);
    expect(find.textContaining('1507'), findsNothing);
  });

  testWidgets('searching from the start drops the lock', (tester) async {
    await lockInMesh(tester);
    await tester.tap(find.text('List'));
    await answer(tester);

    await tester.tap(find.text('Show all results again'));
    await answer(tester);

    expect(find.textContaining('Backups from'), findsNothing);
    expect(find.textContaining('1507'), findsWidgets);
  });

  /// A search through [stops], by their ids here.
  RoutingOptions through(List<TransitPlace> stops) => RoutingOptions(
    via: [
      for (final stop in stops)
        ViaStopOption(stopId: GraphStation.ofPlace(stop).id, name: stop.name),
    ],
  );

  testWidgets('a backup keeps the via stop searched with', (tester) async {
    final last = viaIngolstadt.legs.lastWhere((leg) => leg.isRide).to;
    final own = through([last]);
    await pumpResults(tester, view: ResultsView.graph, options: own);
    for (var i = 0; i < 2; i++) {
      await tester.tap(rideBar('ICE 1009'));
      await answer(tester);
    }
    await tester.tap(find.textContaining('Backup from'));
    await answer(tester);
    await answer(tester);

    expect(from.last, isNot(contains(',')));
    expect(vias.toSet(), {own.via.single.stopId});

    // A result of it carries the search on to its own backups.
    await tester.tap(find.textContaining('Open ·'));
    await answer(tester);
    expect(
      tester
          .widget<ItineraryDetailScreen>(find.byType(ItineraryDetailScreen))
          .options,
      own,
    );
  });

  testWidgets('a station past two via stops is not locked', (tester) async {
    final last = viaIngolstadt.legs.lastWhere((leg) => leg.isRide);
    await pumpResults(
      tester,
      view: ResultsView.graph,
      options: through([last.from, last.to]),
    );
    final searched = vias.length;

    await tester.tap(find.text('München Hbf').first);
    await answer(tester);
    await tester.tap(find.text('Go via München Hbf'));
    await answer(tester);

    expect(
      find.text('Only 2 via stops are possible. Remove one first.'),
      findsOne,
    );
    expect(vias, hasLength(searched));
    expect(find.text('Via München Hbf'), findsNothing);
    expect(rideBar('ICE 1507'), findsOne);
  });

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await answer(tester);
  }

  Future<void> show(WidgetTester tester, String tab) async {
    await tester.tap(find.text(tab));
    await answer(tester);
  }

  final selectedColumn = find.byType(JourneyGraphView);
  int selectedIn(WidgetTester tester) =>
      tester.widget<JourneyGraphView>(selectedColumn).selected;

  group('back', () {
    testWidgets('lets go of a lock before it leaves', (tester) async {
      await lockInMesh(tester);

      await back(tester);
      expect(find.byType(ItineraryListScreen), findsOne);
      expect(find.textContaining('Backups from'), findsNothing);
      expect(rideBar('ICE 1507'), findsOne);

      await back(tester);
      expect(find.byType(ItineraryListScreen), findsNothing);
      expect(find.text('Home'), findsOne);
    });

    testWidgets('does so from the list, with the button on screen', (
      tester,
    ) async {
      await lockInMesh(tester);
      await show(tester, 'List');

      await tester.tap(find.text('Back'));
      await answer(tester);

      expect(find.textContaining('Backups from'), findsNothing);
      expect(find.textContaining('1507'), findsWidgets);

      await tester.tap(find.text('Back'));
      await answer(tester);
      expect(find.text('Home'), findsOne);
    });

    testWidgets('leaves at once a screen opened on a lock', (tester) async {
      await pumpLocked(tester);

      await back(tester);

      expect(find.byType(ItineraryListScreen), findsNothing);
      expect(find.text('Home'), findsOne);
    });

    testWidgets('undoes a station locked there first', (tester) async {
      await pumpLocked(tester);
      // Cut short in the Mesh.
      await tester.tap(find.textContaining(RegExp('^Ingolst')).first);
      await answer(tester);
      await tester.tap(find.text('Go via Ingolstadt Hbf'));
      await answer(tester);
      await answer(tester);
      expect(find.text('Via Ingolstadt Hbf'), findsOne);

      await back(tester);
      expect(find.text('Via Ingolstadt Hbf'), findsNothing);
      expect(find.text('Backups from Ingolstadt Hbf'), findsOne);

      await back(tester);
      expect(find.text('Home'), findsOne);
    });
  });

  testWidgets('the Mesh keeps the journey selected while the list shows', (
    tester,
  ) async {
    await pumpResults(tester, view: ResultsView.graph);
    await tester.tap(rideBar('ICE 1009'));
    await answer(tester);
    final selected = selectedIn(tester);
    expect(selected, isNot(0));

    await show(tester, 'List');
    expect(selectedColumn, findsNothing);
    await show(tester, 'Mesh');

    expect(selectedIn(tester), selected);
  });

  testWidgets('the Mesh is not built for a rider who stays in the list', (
    tester,
  ) async {
    await pumpResults(tester, view: ResultsView.list);

    expect(find.byType(JourneyGraphView, skipOffstage: false), findsNothing);
  });

  testWidgets('the locked list says which backups are too late', (
    tester,
  ) async {
    // Between the two ways on from Ingolstadt.
    await pumpResults(
      tester,
      view: ResultsView.graph,
      arriveBy: DateTime.utc(2026, 10, 27, 19, 30),
    );
    // On the journey it opens on, the last to leave in time.
    await tester.tap(rideBar('ICE 1009'));
    await answer(tester);
    await tester.tap(find.textContaining('Backup from'));
    await answer(tester);
    await answer(tester);
    await show(tester, 'List');

    double topOf(Finder finder) => tester.getTopLeft(finder).dy;
    final cards = find.byType(ItineraryCard);
    expect(cards, findsNWidgets(2));
    final marker = topOf(find.byType(TooLateDivider));
    final (late, inTime) = (
      find.byWidgetPredicate(
        (widget) =>
            widget is ItineraryCard &&
            widget.itinerary.endTime == DateTime.utc(2026, 10, 27, 19, 54),
      ),
      find.byWidgetPredicate(
        (widget) =>
            widget is ItineraryCard &&
            widget.itinerary.endTime == DateTime.utc(2026, 10, 27, 19, 17),
      ),
    );
    expect(topOf(inTime), lessThan(marker));
    expect(topOf(late), greaterThan(marker));
  });

  testWidgets('the locked list goes on to later results', (tester) async {
    await lockInMesh(tester);
    await show(tester, 'List');
    final before = tester.widgetList(find.byType(ItineraryCard)).length;
    // On from a locked ride nothing is earlier.
    expect(find.text('See previous'), findsNothing);
    expect(before, 2);

    await tester.tap(find.text('Load more'));
    await answer(tester);

    expect(cursors, ['LATER|1793124360']);
    expect(tester.widgetList(find.byType(ItineraryCard)).length, 4);
  });

  testWidgets('through a station the locked list also has earlier results', (
    tester,
  ) async {
    await pumpResults(tester, view: ResultsView.graph);
    await tester.tap(find.text('München Hbf').first);
    await answer(tester);
    await tester.tap(find.text('Go via München Hbf'));
    await answer(tester);
    await answer(tester);
    await show(tester, 'List');
    expect(find.text('Via München Hbf.'), findsOne);

    // In view without scrolling.
    await tester.tap(find.text('See previous'));
    await answer(tester);

    expect(cursors, ['EARLIER|1793094000']);
  });

  group('results that take the place of others open at their top', () {
    final list = find.byType(BidirectionalPagedList<Itinerary>);

    /// "See previous" and the first day whole on screen, over the results.
    void expectTopInView(WidgetTester tester) {
      final top = tester.getRect(list).top;
      final previous = tester.getRect(find.text('See previous'));
      final day = tester.getRect(find.byType(DateLabel).first);
      final result = tester.getRect(find.byType(ItineraryCard).first);
      expect(previous.top, greaterThanOrEqualTo(top));
      expect(day.top, greaterThanOrEqualTo(previous.bottom));
      expect(result.top, greaterThanOrEqualTo(day.bottom));
    }

    testWidgets('after going back from a lock', (tester) async {
      await lockInMesh(tester);
      await show(tester, 'List');

      await back(tester);

      expectTopInView(tester);
    });

    testWidgets('however far down the locked ones were', (tester) async {
      await lockInMesh(tester);
      await show(tester, 'List');
      for (var page = 0; page < 5; page++) {
        await tester.scrollUntilVisible(
          find.text('Load more'),
          200,
          scrollable: find.descendant(
            of: list,
            matching: find.byType(Scrollable),
          ),
        );
        await tester.tap(find.text('Load more'));
        await answer(tester);
      }

      await back(tester);

      expectTopInView(tester);
    });

    testWidgets('after searching from the start again', (tester) async {
      await lockInMesh(tester);
      await show(tester, 'List');

      await tester.tap(find.text('Show all results again'));
      await answer(tester);

      expectTopInView(tester);
    });

    testWidgets('after going back from a lock that found nothing', (
      tester,
    ) async {
      isUnreachable = true;
      await lockInMesh(tester);
      await show(tester, 'List');
      expect(list, findsNothing);

      await back(tester);

      expectTopInView(tester);
    });

    testWidgets('when a lock\'s search answers with the list open', (
      tester,
    ) async {
      await pumpResults(tester, view: ResultsView.graph);
      held = Completer<void>();
      await tester.tap(find.text('München Hbf').first);
      await answer(tester);
      await tester.tap(find.text('Go via München Hbf'));
      await answer(tester);
      await show(tester, 'List');
      expect(find.byType(SkeletonList), findsOne);

      held!.complete();
      await answer(tester);

      expect(find.text('Via München Hbf.'), findsOne);
      expectTopInView(tester);
    });

    testWidgets('but where the first ones start, with earlier ones loaded', (
      tester,
    ) async {
      await pumpResults(tester, view: ResultsView.list);
      await tester.tap(find.text('See previous'));
      await answer(tester);
      await show(tester, 'Mesh');
      await tester.tap(find.text('München Hbf').first);
      await answer(tester);
      await tester.tap(find.text('Go via München Hbf'));
      await answer(tester);
      await answer(tester);
      await show(tester, 'List');

      await back(tester);

      final position = tester
          .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)),
          )
          .position;
      expect(position.pixels, 0);
      expect(position.minScrollExtent, lessThan(0));
    });
  });

  testWidgets('ways to catch a ride are listed by departure, and the Mesh '
      'opens on the default one', (tester) async {
    final journey = timed([s5, ice597]);
    own = jsonEncode({
      'itineraries': [journey.sourceJson],
    });
    waysTo = [
      timed([re1]),
      timed([s7]),
    ];
    await pumpResults(tester, view: ResultsView.graph);
    await tester.tap(rideBar('ICE 597'));
    await answer(tester);
    await tester.tap(find.text('Ways to catch ICE 597'));
    await answer(tester);
    await answer(tester);

    // The last to leave with time to spare at the ICE.
    final mesh = tester.widget<JourneyGraphView>(find.byType(JourneyGraphView));
    expect(mesh.graph.itineraries[mesh.selected].startTime, at(8, 10));

    await show(tester, 'List');

    final cards = find.byType(ItineraryCard);
    final tops = {
      for (final card in cards.evaluate())
        (card.widget as ItineraryCard).itinerary.startTime: tester
            .getTopLeft(find.byWidget(card.widget))
            .dy,
    };
    final byPlace = tops.keys.toList()
      ..sort((a, b) => tops[a]!.compareTo(tops[b]!));
    expect(byPlace, [at(8, 0), at(8, 5), at(8, 10)]);
  });

  testWidgets('the list says where a ride is caught from, as the Mesh does', (
    tester,
  ) async {
    // Beside the journey with ICE 1009, one that starts in München.
    final response = jsonDecode(plan) as Map<String, dynamic>;
    final journeys = (response['itineraries'] as List)
        .cast<Map<String, dynamic>>();
    final legs = (journeys.first['legs'] as List).cast<Map<String, dynamic>>();
    final fromMunich = legs.sublist(
      legs.indexWhere((leg) => leg['displayName'] == 'ECE 98'),
    );
    own = jsonEncode({
      ...response,
      'itineraries': [
        journeys.last,
        {
          ...journeys.first,
          'startTime': fromMunich.first['startTime'],
          'legs': fromMunich,
        },
      ],
    });
    await pumpResults(tester, view: ResultsView.graph);
    await tester.tap(rideBar('ICE 1009'));
    await answer(tester);
    await tester.tap(find.text('Ways to catch ICE 1009'));
    await answer(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(CatchFromSheet),
        matching: find.text('München Hbf'),
      ),
    );
    await answer(tester);
    await answer(tester);
    expect(find.text('Ways to catch ICE 1009 from München Hbf'), findsOne);

    await show(tester, 'List');

    expect(find.text('Ways to catch ICE 1009 from München Hbf.'), findsOne);
  });

  group('until its search answers', () {
    testWidgets('the locked list shows no other results', (tester) async {
      held = Completer<void>();
      await lockInMesh(tester);
      await show(tester, 'List');

      expect(find.text('Backups from Ingolstadt Hbf.'), findsOne);
      expect(find.text('Searching…'), findsOne);
      expect(find.byType(SkeletonList), findsOne);
      expect(find.byType(ItineraryCard), findsNothing);

      held!.complete();
      await answer(tester);
      await answer(tester);
      expect(find.byType(SkeletonList), findsNothing);
      expect(find.byType(ItineraryCard), findsWidgets);
    });

    testWidgets('nor when it fails, until a retry works', (tester) async {
      isUnreachable = true;
      await lockInMesh(tester);
      await show(tester, 'List');

      expect(find.textContaining('Could not search again'), findsOne);
      expect(find.byType(ItineraryCard), findsNothing);
      expect(find.byType(SkeletonList), findsNothing);

      isUnreachable = false;
      await tester.tap(find.text('Retry'));
      await answer(tester);
      await answer(tester);
      expect(find.byType(ItineraryCard), findsWidgets);
    });
  });
}
