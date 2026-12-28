import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/results_view.dart';
import 'package:transportia/models/routing_options.dart';
import 'package:transportia/models/routing_params.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/itinerary_list_screen.dart';
import 'package:transportia/services/transitous_geocode_service.dart';
import 'package:transportia/theme/app_colors.dart';
import 'package:transportia/theme/readable_text_scaler.dart';
import 'package:transportia/utils/journey_graph.dart';
import 'package:transportia/utils/time_utils.dart';
import 'package:transportia/widgets/date_label.dart';
import 'package:transportia/widgets/journey/journey_column_header.dart';
import 'package:transportia/widgets/journey/journey_graph_panel.dart';
import 'package:transportia/widgets/journey/journey_graph_view.dart';
import 'package:transportia/widgets/load_more_button.dart';
import 'package:transportia/widgets/too_late_divider.dart';

import '../support/plan_fixtures.dart';

/// A Tuesday; hours from 24 on are the Wednesday after it.
DateTime _at(int hour, [int minute = 0]) =>
    DateTime(2026, 12, 29, hour, minute);

final _nine = _at(9);

/// What the planner answers for a trip from [leaves] to [arrives].
Map<String, dynamic> _trip(DateTime leaves, DateTime arrives) =>
    planItineraryJson(
      departure: leaves,
      rideLength: arrives.difference(leaves),
      withEdgeWalks: false,
      tripId: 'trip-$leaves-$arrives',
    );

/// In time for nine, later and later.
List<Map<String, dynamic>> _inTime() => [
  for (var minute = 0; minute < 50; minute += 10)
    _trip(_at(7, minute), _at(8, minute + 5)),
];

/// Too late for nine.
List<Map<String, dynamic>> _late() => [
  for (var minute = 0; minute < 40; minute += 10)
    _trip(_at(8, minute), _at(9, minute + 5)),
];

void main() {
  late List<Map<String, dynamic>> found;
  late List<Map<String, dynamic>> earlier;
  late List<Map<String, dynamic>> later;
  late List<Map<String, dynamic>> direct;

  setUp(() {
    found = _inTime();
    earlier = [];
    later = _late();
    direct = [];
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient((request) async {
        if (!request.url.path.endsWith('/plan')) {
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
    TimeSelection? time,
    RideLock? catching,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ChangeNotifierProvider<ThemeProvider>(
        create: (_) => ThemeProvider(),
        child: CupertinoApp(
          builder: (_, child) => ReadableTextScale(child: child!),
          home: ItineraryListScreen(
            initialView: view,
            catching: catching,
            params: RoutingParams(
              from: TransitousLocationSuggestion.fromLatLon(
                const LatLng(52.525, 13.369),
              ),
              to: TransitousLocationSuggestion.fromLatLon(
                const LatLng(52.521, 13.413),
              ),
              time: time ?? TimeSelection(dateTime: _nine, isArriveBy: true),
              options: RoutingOptions.defaults,
            ),
          ),
        ),
      ),
    );
    await answer(tester);
  }

  group('the list', () {
    Finder card(DateTime leaves) => find.byWidgetPredicate(
      (widget) =>
          widget is ItineraryCard &&
          isSameMinute(widget.itinerary.startTime, leaves),
    );

    double topOf(WidgetTester tester, Finder finder) =>
        tester.getTopLeft(finder).dy;

    Future<void> tapMore(WidgetTester tester, String label) async {
      await tester.tap(find.text(label));
      await answer(tester);
    }

    /// Everything listed from the top: each day, the marker, and each trip by
    /// when it leaves.
    Future<List<String>> listed(WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 3000);
      await tester.pump();
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      position.jumpTo(position.minScrollExtent);
      await tester.pump();
      final rows = <(double, String)>[
        for (final row in find.byType(DateLabel).evaluate())
          (
            topOf(tester, find.byWidget(row.widget)),
            formatDate((row.widget as DateLabel).start, tz: null),
          ),
        for (final row in find.byType(TooLateDivider).evaluate())
          (
            topOf(tester, find.byWidget(row.widget)),
            'after ${formatTime((row.widget as TooLateDivider).by, tz: null)}',
          ),
        for (final row in find.byType(ItineraryCard).evaluate())
          (
            topOf(tester, find.byWidget(row.widget)),
            formatTime(
              (row.widget as ItineraryCard).itinerary.startTime,
              tz: null,
            ),
          ),
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      return [for (final (_, text) in rows) text];
    }

    testWidgets('opens on its last connection and "Load more", unmarked', (
      tester,
    ) async {
      await pumpResults(tester);

      expect(find.byType(TooLateDivider), findsNothing);
      final last = tester.getRect(card(_at(7, 40)));
      final more = tester.getRect(find.text('Load more'));
      expect(last.bottom, lessThan(more.top));
      expect(more.bottom, lessThan(900));
    });

    testWidgets('marks where they get too late in the place of the button, '
        'and moves nothing', (tester) async {
      await pumpResults(tester);
      final last = topOf(tester, card(_at(7, 40)));
      final button = topOf(tester, find.byType(LoadMoreButton).last);
      await tapMore(tester, 'Load more');

      expect(find.text('Too late for 09:00'), findsOne);
      expect(topOf(tester, card(_at(7, 40))), last);
      // With its room over it.
      expect(topOf(tester, find.byType(TooLateDivider)), button + 12);
      // Nor does an earlier page, or a second later one.
      final marker = topOf(tester, find.byType(TooLateDivider));
      earlier = [_trip(_at(6), _at(7, 5))];
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      position.jumpTo(position.minScrollExtent);
      await tester.pump();
      await tapMore(tester, 'See previous');
      position.jumpTo(0);
      await tester.pump();
      expect(topOf(tester, find.byType(TooLateDivider)), marker);
      expect(await listed(tester), [
        'Tue 29 Dec',
        '06:00',
        '07:00',
        '07:10',
        '07:20',
        '07:30',
        '07:40',
        'after 09:00',
        '08:00',
        '08:10',
        '08:20',
        '08:30',
      ]);
    });

    testWidgets('opens at the marker again, coming back from the Mesh', (
      tester,
    ) async {
      await pumpResults(tester);
      await tapMore(tester, 'Load more');
      final marker = topOf(tester, find.byType(TooLateDivider));
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      position.jumpTo(position.minScrollExtent);
      await tester.pump();

      await tapMore(tester, 'Mesh');
      await tapMore(tester, 'List');
      expect(topOf(tester, find.byType(TooLateDivider)), marker);
    });

    testWidgets('lists by arrival, the minute asked for still in time', (
      tester,
    ) async {
      // The slow one leaves before a fast one that makes it, and a walk the
      // whole way is worked out back from the time asked for.
      direct = [
        walkItineraryJson(
          departure: _at(8, 20),
          length: const Duration(minutes: 40),
        ),
      ];
      found = [
        _trip(_at(8, 11), _at(8, 54)),
        _trip(_at(8, 31), _at(9, 1)),
        _trip(_at(8, 33), _at(8, 58)),
      ];
      await pumpResults(tester);

      expect(await listed(tester), [
        'Tue 29 Dec',
        '08:11',
        '08:33',
        '08:20',
        'after 09:00',
        '08:31',
      ]);
    });

    testWidgets('starts with the marker when all are too late', (tester) async {
      found = _late();
      await pumpResults(tester);

      final previous = tester.getRect(find.text('See previous'));
      final marker = topOf(tester, find.byType(TooLateDivider));
      expect(previous.top, greaterThan(0));
      expect(previous.bottom, lessThan(marker));
      expect((await listed(tester)).take(3), [
        'after 09:00',
        'Tue 29 Dec',
        '08:00',
      ]);
    });

    testWidgets('names a day that starts at the marker under it', (
      tester,
    ) async {
      found = [_trip(_at(22), _at(23)), _trip(_at(23, 50), _at(24, 20))];
      later = [_trip(_at(24, 10), _at(24, 50))];
      await pumpResults(
        tester,
        time: TimeSelection(dateTime: _at(24, 30), isArriveBy: true),
      );
      await tapMore(tester, 'Load more');

      expect(await listed(tester), [
        'Tue 29 Dec',
        '22:00',
        '23:50',
        'after 00:30',
        'Wed 30 Dec',
        '00:10',
      ]);
    });

    for (final (name, time) in [
      ('leaving at a time', TimeSelection(dateTime: _nine, isArriveBy: false)),
      (
        'for now',
        TimeSelection(dateTime: _nine, isArriveBy: true, isDefaultNow: true),
      ),
    ]) {
      testWidgets('a search $name stays as the planner has it', (tester) async {
        found = [_trip(_at(8, 31), _at(9, 14)), _trip(_at(8, 33), _at(8, 58))];
        await pumpResults(tester, time: time);

        // At its top, "See previous" in view.
        expect(topOf(tester, find.text('See previous')), lessThan(200));
        expect(await listed(tester), ['Tue 29 Dec', '08:31', '08:33']);
      });
    }
  });

  group('the Mesh', () {
    /// The painter of the graph behind the columns.
    dynamic painter() =>
        (find
                    .byWidgetPredicate(
                      (widget) =>
                          widget is CustomPaint &&
                          widget.painter.runtimeType.toString() ==
                              '_GraphPainter',
                    )
                    .evaluate()
                    .single
                    .widget
                as CustomPaint)
            .painter;

    DateTime? lateFrom() => painter().lateFrom as DateTime?;

    /// How far down the screen the graph has [time].
    double yOf(WidgetTester tester, DateTime time) {
      final canvas = find.byWidgetPredicate(
        (widget) =>
            widget is CustomPaint &&
            widget.painter.runtimeType.toString() == '_GraphPainter',
      );
      return tester.getTopLeft(canvas).dy + (painter().g.y(time) as double);
    }

    Itinerary selected(WidgetTester tester) => tester
        .widgetList<JourneyColumnHeader>(find.byType(JourneyColumnHeader))
        .singleWhere((header) => header.isSelected)
        .itinerary;

    List<bool> late(WidgetTester tester) => [
      for (final header in tester.widgetList<JourneyColumnHeader>(
        find.byType(JourneyColumnHeader),
      ))
        header.isTooLate,
    ];

    Future<void> loadLater(WidgetTester tester) async {
      tester
          .widget<JourneyGraphPanel>(find.byType(JourneyGraphPanel))
          .onLoadLater!();
      await answer(tester);
    }

    /// Where the times written under the arrivals end, by what they say.
    Map<String, Rect> times(WidgetTester tester) => {
      for (final time
          in find
              .descendant(
                of: find.byType(JourneyGraphView),
                matching: find.textContaining(RegExp(r'^\d\d:\d\d$')),
              )
              .evaluate())
        (time.widget as Text).data!: tester.getRect(find.byWidget(time.widget)),
    };

    testWidgets('opens on the last to leave in time, down to that time', (
      tester,
    ) async {
      await pumpResults(tester, view: ResultsView.graph);

      expect(formatTime(selected(tester).startTime, tz: null), '07:40');
      // Nothing is late yet, and so nothing marked.
      expect(lateFrom(), isNull);
      expect(late(tester), everyElement(isFalse));
      final view = tester.getRect(find.byType(JourneyGraphView));
      for (final time in [_at(7, 30), _at(7, 40), _nine]) {
        expect(yOf(tester, time), inInclusiveRange(view.top, view.bottom));
      }
    });

    testWidgets('holds that time where it is as later ones come in, and '
        'marks them', (tester) async {
      await pumpResults(tester, view: ResultsView.graph);
      final at = yOf(tester, _nine);
      await loadLater(tester);

      expect(yOf(tester, _nine), closeTo(at, 1));
      expect(lateFrom(), _nine);
      expect(formatTime(selected(tester).startTime, tz: null), '07:40');
      expect(late(tester), [
        for (var i = 0; i < 5; i++) false,
        for (var i = 0; i < 4; i++) true,
      ]);
      expect(find.bySemanticsLabel(RegExp('Too late')), findsWidgets);
      final arrival = tester.widget<Text>(find.text('09:05'));
      expect(arrival.style!.color, AppColors.tooLate);
    });

    testWidgets('opens the same with later ones there already', (tester) async {
      await pumpResults(tester);
      await tester.tap(find.text('Load more'));
      await answer(tester);
      await tester.tap(find.text('Mesh'));
      await answer(tester);

      expect(formatTime(selected(tester).startTime, tz: null), '07:40');
      final view = tester.getRect(find.byType(JourneyGraphView));
      expect(yOf(tester, _nine), inInclusiveRange(view.top, view.bottom));
    });

    for (final textScale in [1.0, 2.0]) {
      testWidgets('keeps the times over the line at text size $textScale', (
        tester,
      ) async {
        found = [_trip(_at(7, 40), _at(8, 45)), _trip(_at(7, 50), _at(8, 59))];
        await pumpResults(
          tester,
          view: ResultsView.graph,
          textScale: textScale,
        );
        await loadLater(tester);

        final line = yOf(tester, _nine);
        final written = times(tester);
        expect(written['08:45']!.bottom, lessThan(line));
        expect(written['08:59']!.bottom, lessThan(line));
        final paragraph = tester.renderObject<RenderParagraph>(
          find.text('08:59'),
        );
        expect(paragraph.size.height, lessThan(line - yOf(tester, _at(8, 59))));
      });
    }

    testWidgets('has no line when all are late, and that before any leaves', (
      tester,
    ) async {
      found = [_trip(_at(9, 20), _at(10)), _trip(_at(9, 10), _at(10, 10))];
      await pumpResults(tester, view: ResultsView.graph);

      expect(lateFrom(), isNull);
      expect(late(tester), [true, true]);
      expect(formatTime(selected(tester).endTime, tz: null), '10:00');
    });

    testWidgets('takes a walk alone, and trips after it', (tester) async {
      direct = [walkItineraryJson(departure: _at(8, 30))];
      found = [];
      await pumpResults(tester, view: ResultsView.graph);
      expect(find.text('No routes found.'), findsOne);

      await tester.tap(find.text('List'));
      await answer(tester);
      await tester.tap(find.text('Load more'));
      await answer(tester);
      await tester.tap(find.text('Mesh'));
      await answer(tester);
      expect(formatTime(selected(tester).endTime, tz: null), '09:05');
    });

    testWidgets('opens a search by departure on its first, unmarked', (
      tester,
    ) async {
      await pumpResults(
        tester,
        view: ResultsView.graph,
        time: TimeSelection(dateTime: _at(7), isArriveBy: false),
      );
      await loadLater(tester);

      expect(formatTime(selected(tester).startTime, tz: null), '07:00');
      expect(lateFrom(), isNull);
      expect(late(tester), everyElement(isFalse));
    });

    testWidgets('does not hold a trip to when its first ride leaves', (
      tester,
    ) async {
      // Ways to a trip's first ride are searched to be there by when it
      // leaves, and shown with the trip after it.
      final trip = Itinerary.fromJson(_trip(_nine, _at(11)));
      await pumpResults(
        tester,
        view: ResultsView.graph,
        catching: RideLock(trip, trip.legs.single),
      );

      expect(find.byType(JourneyGraphView), findsOne);
      expect(lateFrom(), isNull);
      expect(late(tester), everyElement(isFalse));
    });
  });
}
