import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:oktoast/oktoast.dart';
import 'package:transportia/models/planner_place.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/itinerary_response.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/providers/journey_locks_controller.dart';
import 'package:transportia/services/journey_graph_service.dart';
import 'package:transportia/services/saved_trips_service.dart';
import 'package:transportia/utils/duration_formatter.dart';
import 'package:transportia/utils/journey_graph.dart';
import 'package:transportia/utils/time_utils.dart';
import 'package:transportia/widgets/journey/catch_from_sheet.dart';
import 'package:transportia/widgets/journey/journey_graph_panel.dart';
import 'package:transportia/widgets/sheet_option.dart';
import 'package:transportia/widgets/journey/journey_graph_view.dart';

import '../support/app_shell.dart';
import '../support/plan_fixtures.dart';
import '../support/trip_plans_fixture.dart';

List<Itinerary> _load(String name) => ItineraryResponse.fromJson(
  jsonDecode(File('test/fixtures/transitous/$name.json').readAsStringSync())
      as Map<String, dynamic>,
).itineraries;

final _query = JourneyQuery(
  // Where the captured journeys start.
  from: const PlannerPlace.at(52.317794, 13.634296),
  to: const PlannerPlace.at(47.54, 9.68),
  time: TimeSelection(
    dateTime: DateTime.utc(2026, 10, 27, 9, 40),
    isArriveBy: false,
  ),
);

void main() {
  final results = _load('plan_journey_graph');
  final onward = _load('plan_journey_graph_onward');
  final viaIngolstadt = results.firstWhere(
    (it) => it.legs.any((leg) => leg.displayName == 'ICE 1009'),
  );
  final ice1009 = viaIngolstadt.legs.firstWhere(
    (leg) => leg.displayName == 'ICE 1009',
  );

  /// Answers a ride lock with the search on from Ingolstadt, joined as the
  /// real service joins it, and anything else with [results].
  late List<JourneyGraphSearch> searches;
  Future<JourneyGraphPage> fakeSearch(JourneyGraphSearch search) async {
    searches.add(search);
    final lock = search.lock;
    if (lock == null) return JourneyGraphPage(results);
    return JourneyGraphPage(continueAfter(lock.itinerary, lock.upTo, onward));
  }

  Itinerary? opened;

  /// The bar of the ride called [name].
  Finder rideBar(String name) => find.byWidgetPredicate(
    (widget) =>
        widget.runtimeType.toString() == '_RideBar' &&
        ((widget as dynamic).ride as GraphRide).leg.displayName == name,
  );

  /// The lines of text on [bar], top to bottom.
  List<Text> linesOn(Finder bar) => [
    for (final line
        in find.descendant(of: bar, matching: find.byType(Text)).evaluate())
      line.widget as Text,
  ];

  /// Fails if the time a walk takes is written over a station's name.
  void expectWalkTimesClear(WidgetTester tester) {
    final onBars = find.byWidgetPredicate(
      (widget) => widget.runtimeType.toString() == '_RideBar',
    );
    final names = [
      for (final marker
          in find
              .byWidgetPredicate(
                (widget) => widget.runtimeType.toString() == '_StationMarker',
              )
              .evaluate())
        tester.getRect(find.byWidget(marker.widget)),
    ];
    expect(names, isNotEmpty);
    for (final text in find.textContaining(RegExp(r'^\d+(h|m)')).evaluate()) {
      final finder = find.byWidget(text.widget);
      if (find.ancestor(of: finder, matching: onBars).evaluate().isNotEmpty) {
        continue;
      }
      final box = tester.getRect(finder);
      expect(
        names.where(box.overlaps),
        isEmpty,
        reason: '${(text.widget as Text).data} at $box',
      );
    }
  }

  /// What the screen shows before anything is locked; set to show a page
  /// more.
  final shown = ValueNotifier<List<Itinerary>>(const []);
  var earlier = 0, later = 0;

  Future<void> pumpPanel(
    WidgetTester tester, {
    RideLock? initialLock,
    JourneyGraphSearcher? search,
    List<Itinerary>? first,
    bool showCopyData = false,
    ValueChanged<Leg>? onRideDetails,
    Size size = const Size(400, 860),
    JourneyQuery? query,
    bool markResults = true,
    DateTime? arriveBy,
  }) async {
    searches = [];
    opened = null;
    earlier = later = 0;
    shown.value = first ?? results;
    final controller = JourneyLocksController(
      query: () => query ?? _query,
      initialLock: initialLock,
      search: search ?? fakeSearch,
    );
    addTearDown(controller.dispose);
    await pumpInAppShell(
      tester,
      OKToast(
        child: ValueListenableBuilder<List<Itinerary>>(
          valueListenable: shown,
          builder: (_, results, _) => JourneyGraphPanel(
            controller: controller,
            results: results,
            onOpen: (itinerary) => opened = itinerary,
            now: () => DateTime.utc(2026, 10, 27, 8),
            onLoadEarlier: () => earlier++,
            onLoadLater: () => later++,
            showCopyData: showCopyData,
            onRideDetails: onRideDetails,
            markResults: markResults,
            arriveBy: arriveBy,
          ),
        ),
      ),
      size: size,
    );
  }

  /// Taps the ride called [name] on the selected result, then the sheet's
  /// "Backup from …": the search on from where it gets off.
  Future<void> openBackupFrom(
    WidgetTester tester,
    String name, {
    bool settle = true,
  }) async {
    await tester.tap(rideBar(name));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Backup from'));
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
  }

  /// Drags the graph sideways by [by], a step at a time as a finger would.
  Future<void> pull(WidgetTester tester, double by) async {
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(JourneyGraphView)),
    );
    for (var i = 0; i < 20; i++) {
      await gesture.moveBy(Offset(by / 20, 0));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  testWidgets('shows the results as they are, with nothing locked', (
    tester,
  ) async {
    await pumpPanel(tester);

    expect(searches, isEmpty);
    expect(rideBar('ICE 1507'), findsOneWidget);
    expect(find.textContaining('Open ·'), findsOneWidget);
  });

  testWidgets('marks results, but not the plans of a trip until it searches', (
    tester,
  ) async {
    await pumpPanel(tester);
    expect(find.byIcon(LucideIcons.timer), findsOneWidget);

    // The shell keeps the page it was first given.
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpPanel(tester, markResults: false);
    expect(find.byIcon(LucideIcons.timer), findsNothing);

    await openBackupFrom(tester, 'ICE 1507');
    expect(find.byIcon(LucideIcons.timer), findsWidgets);
  });

  testWidgets('locking a ride on the selected result searches on from it', (
    tester,
  ) async {
    await pumpPanel(tester);

    await openBackupFrom(tester, 'ICE 1507');

    expect(searches, hasLength(1));
    expect(searches.single.lock?.upTo.displayName, 'ICE 1507');
    expect(find.textContaining('Backups from'), findsOneWidget);
  });

  testWidgets('tapping a ride off the selected result selects one instead', (
    tester,
  ) async {
    await pumpPanel(tester);

    await tester.tap(rideBar('ICE 1009'));
    await tester.pumpAndSettle();

    expect(searches, isEmpty);
    await tester.tap(find.textContaining('Open ·'));
    expect(opened, same(viaIngolstadt));
  });

  testWidgets('writes no walk time over a station name', (tester) async {
    await pumpPanel(tester);
    expectWalkTimesClear(tester);
  });

  testWidgets('a lock badge pushes the name down, and the walk time with it', (
    tester,
  ) async {
    // Its last ride locked, the name under it hangs below the badge, right
    // where the walk after it would say how long it takes.
    final journey = results.first;
    final last = journey.legs.lastWhere((leg) => leg.isRide);
    await pumpPanel(
      tester,
      initialLock: RideLock(journey, last),
      search: (_) async => JourneyGraphPage([journey]),
    );
    expect(find.byType(JourneyGraphView), findsOneWidget);
    expectWalkTimesClear(tester);
  });

  testWidgets('opens on a fixed journey and fills in the search on from it', (
    tester,
  ) async {
    await pumpPanel(tester, initialLock: RideLock(viaIngolstadt, ice1009));

    expect(searches, hasLength(1));
    expect(searches.single.lock?.key, GraphRide.keyOf(ice1009));
    expect(find.text('Backups from Ingolstadt Hbf'), findsOneWidget);

    await tester.tap(find.textContaining('Open ·'));
    final legs = opened!.legs;
    expect(legs.map((leg) => leg.displayName), contains('ICE 1009'));
    // The first way on is the journey's own: it opens on the other one.
    expect(legs.last.endTime, onward.last.legs.last.endTime);
  });

  group('a backup', () {
    /// The ways on from Ingolstadt that [onward] finds, searched from the
    /// Mesh with the journey by ICE 1009 selected.
    Future<void> backUp(
      WidgetTester tester,
      List<Itinerary> onward, {
      DateTime? arriveBy,
    }) async {
      await pumpPanel(
        tester,
        first: [viaIngolstadt],
        arriveBy: arriveBy,
        search: (search) async => JourneyGraphPage(
          continueAfter(search.lock!.itinerary, search.lock!.upTo, onward),
        ),
      );
      await openBackupFrom(tester, 'ICE 1009');
      await tester.tap(find.textContaining('Open ·'));
    }

    final [own, other] = onward;

    testWidgets('opens on the first way but the journey\'s own', (
      tester,
    ) async {
      await backUp(tester, [own, other]);

      expect(opened!.endTime, other.endTime);
    });

    /// By the next train of the journey's own way, and then another way: no
    /// help to a rider who misses that train.
    final sameTrain = own.withLegs(own.legs.sublist(0, own.legs.length - 1));

    testWidgets('opens on one without the train that may be missed', (
      tester,
    ) async {
      await backUp(tester, [own, sameTrain, other]);

      expect(opened!.endTime, other.endTime);
    });

    testWidgets('opens on another way by that train where all take it', (
      tester,
    ) async {
      await backUp(tester, [own, sameTrain]);

      expect(opened!.endTime, sameTrain.endTime);
    });

    testWidgets('does so too with a time to arrive by', (tester) async {
      await backUp(tester, [
        own,
        other,
      ], arriveBy: other.endTime.add(const Duration(hours: 1)));

      expect(opened!.endTime, other.endTime);
    });

    testWidgets('says so when there is no other way', (tester) async {
      await backUp(tester, [own]);

      expect(opened!.endTime, own.endTime);
      expect(
        find.text('No other way on from Ingolstadt Hbf found'),
        findsOneWidget,
      );
    });

    testWidgets('opens on the one way on that is another', (tester) async {
      await backUp(tester, [other]);

      expect(opened!.endTime, other.endTime);
      expect(find.text('Only one way on from Ingolstadt Hbf'), findsOneWidget);
    });
  });

  testWidgets('going on from the last ride is no backup', (tester) async {
    final last = viaIngolstadt.legs.lastWhere((leg) => leg.isRide);
    await pumpPanel(tester, initialLock: RideLock(viaIngolstadt, last));

    expect(find.textContaining('Onward from'), findsOneWidget);
    expect(find.textContaining('Backups from'), findsNothing);
  });

  testWidgets('removing the lock goes back to the results', (tester) async {
    await pumpPanel(tester, initialLock: RideLock(viaIngolstadt, ice1009));

    await tester.tap(find.text('Backups from Ingolstadt Hbf'));
    await tester.pumpAndSettle();

    expect(searches, hasLength(1));
    expect(find.text('Backups from Ingolstadt Hbf'), findsNothing);
    expect(rideBar('ICE 1507'), findsOneWidget);
  });

  testWidgets('locking a station searches again through it', (tester) async {
    await pumpPanel(tester);

    await tester.tap(find.text('München Hbf').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go via München Hbf'));
    await tester.pumpAndSettle();

    expect(searches, hasLength(1));
    expect(searches.single.lock, isNull);
    expect(searches.single.via.single.name, 'München Hbf');
    expect(find.text('Via München Hbf'), findsOneWidget);
  });

  testWidgets('a failed search says so and keeps what is shown', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      search: (search) => Future.error(const SocketException('offline')),
    );

    await openBackupFrom(tester, 'ICE 1507');

    expect(find.textContaining('Could not search again'), findsOneWidget);
    expect(rideBar('ICE 1507'), findsOneWidget);
  });

  testWidgets('says how many ways it could not check, and retries', (
    tester,
  ) async {
    // The planner could not plan two of the ways on whole: without their
    // change walks they are left out, and the tip says so.
    var checked = false;
    await pumpPanel(
      tester,
      search: (search) async {
        searches.add(search);
        final lock = search.lock;
        if (lock == null) return JourneyGraphPage(results);
        final joined = continueAfter(lock.itinerary, lock.upTo, onward);
        return checked
            ? JourneyGraphPage(joined)
            : JourneyGraphPage(joined.take(1).toList(), unchecked: 2);
      },
    );

    await openBackupFrom(tester, 'ICE 1507');

    expect(find.text('Could not check 2 more ways.'), findsOneWidget);
    checked = true;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Could not check 2 more ways.'), findsNothing);
    expect(find.text('Retry'), findsNothing);
    expect(searches.where((s) => s.lock != null), hasLength(2));
  });

  testWidgets('an answer to an older search is dropped', (tester) async {
    final slow = Completer<JourneyGraphPage>();
    var calls = 0;
    await pumpPanel(
      tester,
      search: (search) {
        searches.add(search);
        calls++;
        // The first search hangs; the second, unlocking, is not sent.
        return calls == 1
            ? slow.future
            : Future.value(JourneyGraphPage(results));
      },
    );

    await openBackupFrom(tester, 'ICE 1507', settle: false);
    await tester.tap(find.textContaining('Backups from'));
    await tester.pumpAndSettle();
    slow.complete(
      JourneyGraphPage(continueAfter(viaIngolstadt, ice1009, onward)),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Backups from'), findsNothing);
    expect(rideBar('ICE 1507'), findsOneWidget);
  });

  testWidgets('keeps the time axis on screen when scrolled across', (
    tester,
  ) async {
    await pumpPanel(tester);
    final axis = find.byWidgetPredicate(
      (widget) =>
          widget is CustomPaint &&
          widget.painter.runtimeType.toString() == '_AxisPainter',
    );
    final left = tester.getTopLeft(find.byType(JourneyGraphView)).dx;
    expect(tester.getTopLeft(axis).dx, left);

    // Within the results, so no page is asked for.
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(JourneyGraphView)),
    );
    await gesture.moveBy(const Offset(-150, 0));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(axis).dx, left);
  });

  group('pulled past an edge', () {
    testWidgets('asks for later results past the right edge', (tester) async {
      await pumpPanel(tester);

      await pull(tester, -400);

      expect(later, 1);
      expect(earlier, 0);
    });

    testWidgets('asks for earlier results past the left edge', (tester) async {
      await pumpPanel(tester);

      await pull(tester, 400);

      expect(earlier, 1);
      expect(later, 0);
    });

    testWidgets('a short pull asks for nothing', (tester) async {
      await pumpPanel(tester);

      await pull(tester, 40);

      expect(earlier, 0);
    });

    testWidgets('keeps the selected result when a page comes in', (
      tester,
    ) async {
      await pumpPanel(tester, first: results.sublist(1));
      await tester.tap(rideBar('ICE 1009'));
      await tester.pumpAndSettle();

      shown.value = results;
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Open ·'));

      expect(opened, same(viaIngolstadt));
    });
  });

  group('with only a walk found', () {
    final walk = Itinerary.fromJson(
      walkItineraryJson(departure: DateTime.utc(2026, 10, 27, 9)),
    );

    testWidgets('outlasts being built again and its clock', (tester) async {
      await pumpPanel(tester, first: [walk]);
      expect(find.text('No routes found.'), findsOneWidget);

      shown.value = [walk];
      await tester.pump();
      await tester.pump(const Duration(minutes: 1));

      expect(find.text('No routes found.'), findsOneWidget);
    });

    testWidgets('picks the first ride of a page that comes in', (tester) async {
      await pumpPanel(tester, first: [walk]);

      shown.value = [walk, ...results];
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Open ·'));

      expect(opened, same(JourneyGraph.build(results).itineraries.first));
    });

    testWidgets('a later result picked is let go with the rides, and rides '
        'after that open on their first', (tester) async {
      await pumpPanel(tester);
      await tester.tap(rideBar('ICE 1009'));
      await tester.pumpAndSettle();

      shown.value = [walk];
      await tester.pumpAndSettle();
      expect(find.text('No routes found.'), findsOneWidget);

      // Fewer than there were: the old place in the row is past the end.
      shown.value = [walk, results.first];
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Open ·'));

      expect(opened, same(results.first));
    });
  });

  group('copying the canvas data', () {
    testWidgets('has no button unless asked for', (tester) async {
      await pumpPanel(tester);

      expect(find.text('Copy canvas data'), findsNothing);
    });

    testWidgets('copies what it draws, enough to draw it again', (
      tester,
    ) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await pumpPanel(tester, showCopyData: true);

      await tester.tap(find.text('Copy canvas data'));
      await tester.pump();

      expect(find.text('Copied'), findsOneWidget);
      final data = jsonDecode(copied!) as Map<String, dynamic>;
      final again = JourneyGraph.build(
        ItineraryResponse.fromJson({
          'itineraries': data['itineraries'],
        }).itineraries,
      );
      final graph = JourneyGraph.build(results);
      expect(again.columnCount, graph.columnCount);
      expect(
        [for (final ride in again.rides) ride.key],
        [for (final ride in graph.rides) ride.key],
      );
      expect(data['rides'], hasLength(graph.rides.length));
      expect(data['columns'], hasLength(graph.columnCount));
      // Without the shapes for the map, which are most of a result.
      expect(copied, isNot(contains('legGeometry')));

      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Copy canvas data'), findsOneWidget);
    });
  });

  group('names on rides', () {
    testWidgets('shows what a name has in brackets on lines of its own', (
      tester,
    ) async {
      await pumpPanel(tester);
      final lines = linesOn(rideBar('RB15 (84284)').first);
      String text(Iterable<Text> lines) =>
          lines.map((line) => line.data).join();
      final name = lines.where((line) => line.style!.fontSize == 12);
      // The note, then how long the ride takes, both smaller than the name.
      final note = lines.where((line) => line.style!.fontSize == 11);

      expect(text(name).replaceAll('-', ''), 'RB15');
      expect(text(note), startsWith('84284'));
      expect(lines.indexOf(note.first), greaterThan(lines.indexOf(name.last)));
    });

    testWidgets('cuts nothing short, however narrow the bar', (tester) async {
      for (final name in ['plan_journey_graph', 'plan_same_departure']) {
        await pumpPanel(tester, first: _load(name));
        final bars = find.byWidgetPredicate(
          (widget) => widget.runtimeType.toString() == '_RideBar',
        );
        expect(bars, findsWidgets);
        for (final bar in bars.evaluate()) {
          final box = bar.renderObject! as RenderBox;
          final edges = box.localToGlobal(Offset.zero) & box.size;
          final lines = find.descendant(
            of: find.byElementPredicate((element) => element == bar),
            matching: find.byType(RichText),
          );
          for (final line in lines.evaluate()) {
            final text = line.renderObject! as RenderParagraph;
            final at = text.localToGlobal(Offset.zero) & text.size;
            final drawn = (line.widget as RichText).text.toPlainText();
            expect(
              text.getMaxIntrinsicWidth(double.infinity),
              lessThanOrEqualTo(text.size.width + 0.01),
              reason: '"$drawn" is cut short',
            );
            expect(
              at.left >= edges.left &&
                  at.top >= edges.top &&
                  at.right <= edges.right &&
                  at.bottom <= edges.bottom + 0.01,
              isTrue,
              reason: '"$drawn" runs past its bar',
            );
          }
        }
      }
    });

    testWidgets('shows how long each ride takes, not when it leaves', (
      tester,
    ) async {
      await pumpPanel(tester);
      final ice1507 = results
          .expand((it) => it.legs)
          .firstWhere((leg) => leg.displayName == 'ICE 1507');
      final lines = [
        for (final line in linesOn(rideBar('ICE 1507'))) line.data!,
      ];

      expect(
        lines.join(' '),
        endsWith(
          formatDuration(
            ice1507.endTime.difference(ice1507.startTime).inSeconds,
          ),
        ),
      );
      expect(lines, isNot(contains(formatTime(ice1507.startTime, tz: null))));
    });
  });

  testWidgets('a ride\'s sheet also opens its details', (tester) async {
    Leg? details;
    await pumpPanel(tester, onRideDetails: (leg) => details = leg);

    await tester.tap(rideBar('ICE 1507'));
    await tester.pumpAndSettle();
    // Headed by the ride's badge and where it goes, as on a departure board.
    final sheet = find.byType(ActionSheetCard);
    expect(
      find.descendant(of: sheet, matching: find.text('ICE 1507')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.textContaining(RegExp('^to '))),
      findsOneWidget,
    );
    await tester.tap(find.text('Ride details'));
    await tester.pumpAndSettle();

    expect(details?.displayName, 'ICE 1507');
    expect(searches, isEmpty);
  });

  testWidgets('Save keeps the focused journey, and its column says so', (
    tester,
  ) async {
    SavedTripsService.savedTripsListenable.value = const [];
    await pumpPanel(tester);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(await SavedTripsService.getSavedTrips(), hasLength(1));
    expect(find.text('Saved'), findsOneWidget);
    // The button's mark and the column's, in the header.
    expect(find.byIcon(LucideIcons.bookmarkCheck), findsNWidgets(2));
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(days: 2));
    await tester.pumpAndSettle();
  });

  testWidgets('Ways to catch keeps the ride and searches for ways to it', (
    tester,
  ) async {
    await pumpPanel(tester);

    await tester.tap(rideBar('ICE 1507'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ways to catch ICE 1507'));
    await tester.pumpAndSettle();

    // Every result starts at one place: nothing to ask.
    expect(find.text('From where?'), findsNothing);
    expect(searches.single.catchRide?.upTo.displayName, 'ICE 1507');
    expect(searches.single.query.from, _query.from);
    expect(searches.single.lock, isNull);
    expect(find.text('Ways to catch ICE 1507'), findsOneWidget);
  });

  testWidgets('a train boarded apart is caught where the selected one boards', (
    tester,
  ) async {
    // Alexanderplatz → München Hbf: ICE 371 from Berlin Hbf in one result,
    // from Südkreuz in the other, drawn as one bar.
    final oneTrain = _load('plan_one_train');
    await pumpPanel(tester, first: oneTrain);
    final viaSuedkreuz = oneTrain.indexWhere(
      (it) => it.legs.any(
        (leg) =>
            leg.displayName == 'ICE 371' && leg.from.name.contains('Südkreuz'),
      ),
    );
    expect(rideBar('ICE 371'), findsOneWidget);

    await tester.tap(
      find.text(formatDuration(oneTrain[viaSuedkreuz].duration)),
    );
    await tester.pumpAndSettle();
    await tester.tap(rideBar('ICE 371'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ways to catch ICE 371'));
    await tester.pumpAndSettle();

    expect(searches.single.catchRide?.upTo.from.name, contains('Südkreuz'));
  });

  testWidgets(
    'a journey starting on a shared train midway is named beside it',
    (tester) async {
      // Plan B gets on ICE 371 at Südkreuz, where it starts; Plan A at Berlin
      // Hbf, before it. The bar starts at Berlin Hbf.
      final [fromHbf, fromSuedkreuz] = _load('plan_one_train');
      await pumpPanel(
        tester,
        first: [
          fromHbf,
          fromSuedkreuz.withLegs([
            ...fromSuedkreuz.legs.skipWhile(
              (leg) => leg.displayName != 'ICE 371',
            ),
          ]),
        ],
      );
      final bar = tester.getRect(rideBar('ICE 371'));
      final name = tester.getRect(find.text('Südkreuz'));

      // In its own column, clear of the bar and the name written on it.
      expect(name.overlaps(bar), isFalse);
      expect(name.center.dy, closeTo(bar.top, bar.height / 2));
    },
  );

  testWidgets('catching a ride marks what it keeps: the ride and after it', (
    tester,
  ) async {
    final journey = results.first; // S46, ICE 1507, ECE 98, tram 1
    await pumpPanel(
      tester,
      search: (search) async {
        searches.add(search);
        return JourneyGraphPage([journey]);
      },
    );

    await tester.tap(rideBar('ICE 1507'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ways to catch ICE 1507'));
    await tester.pumpAndSettle();

    // ICE 1507 and the two rides after it; not the S46 that gets to it,
    // which is what the search varies.
    final badges = find.byWidgetPredicate(
      (widget) => widget.runtimeType.toString() == '_LockBadge',
    );
    expect(badges, findsNWidgets(3));
    final s46 = tester.getRect(rideBar('S46'));
    for (final badge in badges.evaluate()) {
      final at = tester.getRect(find.byWidget(badge.widget));
      expect(at.overlaps(s46.inflate(4)), isFalse);
    }
    // The search found no other way, and says so.
    expect(find.text('No other way to ICE 1507 found'), findsOneWidget);
  });

  group('Ways to catch, when the journeys start apart', () {
    // Plan A from Alexanderplatz; the S3 journey from Berlin Hbf on.
    final fromAlex = tripPlanA();
    final fromHbf = tripPlanSlice(2, 2);
    final alex = PlannerPlace.at(
      fromAlex.legs.first.from.lat,
      fromAlex.legs.first.from.lon,
    );

    Future<void> pumpApart(WidgetTester tester, {JourneyQuery? query}) =>
        pumpPanel(
          tester,
          query: query,
          first: [fromAlex, fromHbf],
          // Tall enough for the tram at the far end.
          size: const Size(400, 1800),
          search: (search) async {
            searches.add(search);
            return JourneyGraphPage([fromAlex]);
          },
        );

    /// [text] in the question, not on the graph behind it.
    Finder asked(String text) => find.descendant(
      of: find.byType(CatchFromSheet),
      matching: find.text(text),
    );

    Future<void> catchTram(WidgetTester tester) async {
      await tester.tap(rideBar('4'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ways to catch 4'));
      await tester.pumpAndSettle();
    }

    testWidgets('asks where from, the focused journey\'s start first', (
      tester,
    ) async {
      await pumpApart(tester);
      await catchTram(tester);

      expect(find.text('From where?'), findsOneWidget);
      expect(searches, isEmpty);
      final alexRow = tester.getTopLeft(asked('Near Alexanderplatz'));
      final hbfRow = tester.getTopLeft(asked('Berlin Hbf'));
      expect(alexRow.dy, lessThan(hbfRow.dy));
      expect(find.text('Where this journey starts'), findsOneWidget);
      expect(find.text('Where another journey starts'), findsOneWidget);
    });

    testWidgets('names a trip\'s plans by their letters', (tester) async {
      await pumpApart(tester);
      final planA = SavedTrip.fromItinerary(itinerary: fromAlex);
      await SavedTripsService.saveTrip(planA);
      await SavedTripsService.saveTrip(
        SavedTrip.fromItinerary(itinerary: fromHbf),
        into: planA.group,
      );
      await tester.pumpAndSettle();
      await catchTram(tester);

      expect(asked('Where Plan A starts'), findsOneWidget);
      expect(asked('Where Plan B starts'), findsOneWidget);
    });

    testWidgets('searches from the start picked, and the chip names it', (
      tester,
    ) async {
      await pumpApart(tester);
      await catchTram(tester);
      await tester.tap(asked('Berlin Hbf'));
      await tester.pumpAndSettle();

      final from = searches.single.query.from;
      expect(from, isA<PlannerStop>());
      expect(from.query, fromHbf.legs.first.from.stopId);
      expect(searches.single.catchRide?.upTo.displayName, '4');
      expect(find.text('Ways to catch 4 from Berlin Hbf'), findsOneWidget);
    });

    testWidgets('picking where the search starts names no start', (
      tester,
    ) async {
      final fromHere = JourneyQuery(
        from: alex,
        to: _query.to,
        time: _query.time,
      );
      await pumpApart(tester, query: fromHere);
      await catchTram(tester);
      await tester.tap(asked('Near Alexanderplatz'));
      await tester.pumpAndSettle();

      expect(searches.single.query.from, alex);
      expect(find.text('Ways to catch 4'), findsOneWidget);
      expect(find.textContaining('Ways to catch 4 from'), findsNothing);
    });

    testWidgets('going back from the question searches nothing', (
      tester,
    ) async {
      await pumpApart(tester);
      await catchTram(tester);
      await tester.tap(find.bySemanticsLabel('Close'));
      await tester.pumpAndSettle();

      expect(find.text('From where?'), findsNothing);
      expect(searches, isEmpty);
    });

    testWidgets('does not offer a start where the ride is boarded', (
      tester,
    ) async {
      await pumpApart(tester);
      await tester.tap(rideBar('ICE 597'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ways to catch ICE 597'));
      await tester.pumpAndSettle();

      // Berlin Hbf is where ICE 597 leaves: only Alexanderplatz is left,
      // and the search starts elsewhere.
      expect(find.text('From where?'), findsNothing);
      expect(searches.single.query.from, alex);
      expect(
        find.text('Ways to catch ICE 597 from near Alexanderplatz'),
        findsOneWidget,
      );
    });

    testWidgets('searches from the one start shown, not the query\'s', (
      tester,
    ) async {
      // As after catching from Berlin Hbf: every way shown starts there.
      final aFromHbf = tripPlanSlice(0, 2);
      await pumpPanel(
        tester,
        first: [aFromHbf],
        size: const Size(400, 1800),
        search: (search) async {
          searches.add(search);
          return JourneyGraphPage([aFromHbf]);
        },
      );
      await catchTram(tester);

      expect(find.text('From where?'), findsNothing);
      expect(searches.single.query.from.query, aFromHbf.legs.first.from.stopId);
      expect(find.text('Ways to catch 4 from Berlin Hbf'), findsOneWidget);
    });
  });
}
