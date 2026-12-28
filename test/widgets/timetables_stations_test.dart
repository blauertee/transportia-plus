import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/utils/time_utils.dart';
import 'package:transportia/widgets/date_label.dart';
import 'package:transportia/widgets/error_notice.dart';
import 'package:transportia/widgets/load_more_button.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/models/saved_place.dart';
import 'package:transportia/models/transitous/enums.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/timetables_screen.dart';
import 'package:transportia/services/favorites_service.dart';
import 'package:transportia/screens/location_search_screen.dart';
import 'package:transportia/services/saved_places_service.dart';

FavoritePlace _favourite({
  required String id,
  required String name,
  String type = 'STOP',
  String? label,
  double lat = 52.5,
  double lon = 13.4,
  // Defaults to a real feed id, because that is what makes a station
  // offerable here. Pass null for one kept before ids were stored.
  String? stopId = 'de-DELFI_de:11000:900100003',
}) => FavoritePlace(
  id: id,
  name: name,
  label: label,
  type: type,
  stopId: type.toUpperCase() == 'STOP' ? stopId : null,
  lat: lat,
  lon: lon,
  addedAt: DateTime.utc(2026, 1, 1),
);

SavedPlace _stop({
  required String name,
  String type = 'STOP',
  double lat = 52.52,
  double lon = 13.41,
  String? stopId = 'de-DELFI_de:11000:900120005',
}) => SavedPlace(
  name: name,
  type: type,
  lat: lat,
  lon: lon,
  stopId: type.toUpperCase() == 'STOP' ? stopId : null,
  importance: SavedPlacesService.initialImportance,
);

TransitousClient _clientReturning(
  Future<http.Response> Function(http.Request request) handler,
) => TransitousClient(httpClient: MockClient(handler));

/// A stop the server knows but which has nothing leaving right now — enough to
/// prove the departures view was reached.
Future<http.Response> _emptyDepartures(http.Request request) async =>
    http.Response(
      jsonEncode({'stopTimes': <Object>[]}),
      200,
      headers: {'content-type': 'application/json'},
    );

Future<http.Response> _serverError(http.Request request) async =>
    http.Response('upstream is down', 502);

Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(420, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    ChangeNotifierProvider<ThemeProvider>(
      create: (_) => ThemeProvider(),
      child: WidgetsApp(
        color: const Color(0xFF000000),
        localizationsDelegates: const [
          DefaultWidgetsLocalizations.delegate,
          DefaultCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en', 'US')],
        onGenerateRoute: (settings) => PageRouteBuilder<void>(
          settings: settings,
          pageBuilder: (_, _, _) => const TimetablesScreen(),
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
    FavoritesService.favoritesListenable.value = const [];
    TransitousClient.instance = _clientReturning(_emptyDepartures);
  });

  tearDown(() => TransitousClient.instance = TransitousClient());

  testWidgets('with nothing remembered it still says what to do', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('Tap the heart on a place to keep it here.'), findsOne);
  });

  testWidgets('recent stops are offered before anything is searched for', (
    tester,
  ) async {
    // Choosing a stop is what this screen is for, and the stops already
    // picked here are the likeliest answers.
    await SavedPlacesService.savePlaces(
      bucket: SavedPlacesBucket.timetable,
      places: [
        _stop(name: 'Alexanderplatz'),
        _stop(name: 'Hauptbahnhof'),
      ],
    );

    await _pump(tester);

    expect(find.text('RECENT'), findsOneWidget);
    expect(find.text('Alexanderplatz'), findsOneWidget);
    expect(find.text('Hauptbahnhof'), findsOneWidget);
  });

  testWidgets('a remembered place that is not a stop is left out', (
    tester,
  ) async {
    // The screen can only open departures for a stop, so anything else would
    // be a dead end.
    await SavedPlacesService.savePlaces(
      bucket: SavedPlacesBucket.timetable,
      places: [_stop(name: 'Somewhere', type: 'ADDRESS')],
    );

    await _pump(tester);

    expect(find.text('Somewhere'), findsNothing);
  });

  testWidgets('favourite stations appear, and only the stations', (
    tester,
  ) async {
    await FavoritesService.saveFavorite(
      _favourite(id: 'a', name: 'Ostkreuz', label: 'Home'),
    );
    await FavoritesService.saveFavorite(
      _favourite(id: 'b', name: 'A street', type: 'ADDRESS', lat: 52.1),
    );

    await _pump(tester);

    expect(find.text('FAVOURITES'), findsOneWidget);
    // The alias leads, the searched name sits under it.
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Ostkreuz'), findsOneWidget);
    expect(find.text('A street'), findsNothing);
  });

  testWidgets('no favourite station means no favourites section', (
    tester,
  ) async {
    await FavoritesService.saveFavorite(
      _favourite(id: 'b', name: 'A street', type: 'ADDRESS'),
    );

    await _pump(tester);

    // The heading stays — it is where you are told how to fill the list —
    // but the address is not offered, because it cannot answer a departure
    // board.
    expect(find.text('A street'), findsNothing);
    expect(find.text('None of your favourites is a stop.'), findsOne);
  });

  testWidgets('the screen is the stop search, not a door to one', (
    tester,
  ) async {
    // It used to keep a read-only field that pushed a picker showing the same
    // two lists. One search field, on this screen, and no route to push.
    await _pump(tester);

    expect(find.byType(LocationSearchBody), findsOneWidget);
    expect(find.byType(EditableText), findsOneWidget);
  });

  testWidgets('a point on the map is not offered for a stop', (tester) async {
    // A coordinate cannot answer a departure board.
    await _pump(tester);
    expect(find.bySemanticsLabel('Pick a point on the map'), findsNothing);
  });

  group('opening a favourite', () {
    testWidgets('tapping one opens its departures, with no second search', (
      tester,
    ) async {
      // The whole point of the screen: picking a stop is the question, so the
      // answer should not be another field to fill in.
      await FavoritesService.saveFavorite(
        _favourite(id: 'a', name: 'Ostkreuz'),
      );

      await _pump(tester);
      await tester.tap(find.text('Ostkreuz'));
      await tester.pumpAndSettle();

      expect(find.byType(LocationSearchBody), findsNothing);
      expect(find.byType(EditableText), findsNothing);
      expect(find.text('Ostkreuz'), findsOneWidget);
    });

    testWidgets('the stop the server is asked about is the feed id', (
      tester,
    ) async {
      // A favourite's own id is local ('fav_<micros>'); sending it would 400.
      String? askedFor;
      TransitousClient.instance = _clientReturning((request) {
        askedFor = request.url.queryParameters['stopId'];
        return _emptyDepartures(request);
      });
      await FavoritesService.saveFavorite(
        _favourite(id: 'a', name: 'Ostkreuz', stopId: 'de-DELFI_stop:42'),
      );

      await _pump(tester);
      await tester.tap(find.text('Ostkreuz'));
      await tester.pumpAndSettle();

      expect(askedFor, 'de-DELFI_stop:42');
    });

    testWidgets('a station with no stored id is not offered', (tester) async {
      // Kept before the id was recorded. Tapping it could only fail, so it is
      // left out rather than offered as a dead end.
      await FavoritesService.saveFavorite(
        _favourite(id: 'a', name: 'Ostkreuz', stopId: null),
      );

      await _pump(tester);

      expect(find.text('Ostkreuz'), findsNothing);
      expect(find.text('None of your favourites is a stop.'), findsOne);
    });

    testWidgets('a recent stop with no stored id is not offered', (
      tester,
    ) async {
      await SavedPlacesService.savePlaces(
        bucket: SavedPlacesBucket.timetable,
        places: [_stop(name: 'Alexanderplatz', stopId: null)],
      );

      await _pump(tester);

      expect(find.text('Alexanderplatz'), findsNothing);
    });

    testWidgets('a failed load says so instead of asking again', (
      tester,
    ) async {
      // The reported bug: the failure left the body with nothing to show, so
      // it fell back to the picker and a second search bar appeared under the
      // stop that had just been chosen.
      TransitousClient.instance = _clientReturning(_serverError);
      await FavoritesService.saveFavorite(
        _favourite(id: 'a', name: 'Ostkreuz'),
      );

      await _pump(tester);
      await tester.tap(find.text('Ostkreuz'));
      await tester.pumpAndSettle();

      expect(find.byType(ErrorNotice), findsOneWidget);
      expect(find.byType(LocationSearchBody), findsNothing);
      // The stop stays chosen, so retrying does not mean picking it again.
      expect(find.text('Ostkreuz'), findsOneWidget);
    });
  });

  group('remembering a stop', () {
    const alexId = 'de-DELFI_de:11000:900100003';

    /// Answers the geocoder and the departure board with the real captures.
    Future<http.Response> captured(http.Request request) async {
      final path = request.url.path;
      final name = path.contains('geocode')
          ? 'geocode.json'
          : path.contains('stoptimes')
          ? 'stoptimes.json'
          : null;
      if (name == null) return http.Response('not captured', 404);
      return http.Response(
        File('test/fixtures/transitous/$name').readAsStringSync(),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }

    Future<List<SavedPlace>> remembered() =>
        SavedPlacesService.loadPlaces(bucket: SavedPlacesBucket.timetable);

    testWidgets('a pick is remembered once, with its id and what serves it', (
      tester,
    ) async {
      // It used to be written twice — by the search without the id, and by
      // this screen — and whichever landed last won.
      TransitousClient.instance = _clientReturning(captured);
      await _pump(tester);

      await tester.enterText(find.byType(EditableText), 'Alexanderplatz');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      await tester.tap(find.text('S+U Alexanderplatz Bhf (Berlin)'));
      await tester.pumpAndSettle();

      final stored = await remembered();
      expect(stored, hasLength(1));
      expect(stored.single.stopId, alexId);
      expect(stored.single.modes, contains(TransitMode.subway));
    });

    testWidgets('opening a board fills in what serves a remembered stop', (
      tester,
    ) async {
      // Remembered before modes were, and picked from the recents, so the
      // geocoder is never asked again: the board is the one that can say.
      TransitousClient.instance = _clientReturning(captured);
      await SavedPlacesService.savePlaces(
        bucket: SavedPlacesBucket.timetable,
        places: [_stop(name: 'Alexanderplatz', stopId: alexId)],
      );
      expect((await remembered()).single.modes, isEmpty);

      await _pump(tester);
      await tester.tap(find.text('Alexanderplatz'));
      await tester.pumpAndSettle();

      expect((await remembered()).single.modes, contains(TransitMode.subway));
    });
  });

  group('the day of a board', () {
    /// Far enough off to be after any day the test runs on.
    final later = DateTime(2099, 1, 5, 5, 12);

    /// A bus leaving at [at], headed for the time it leaves, to be found by.
    Map<String, Object?> leaving(DateTime at) => {
      'place': {
        'name': 'Ostkreuz',
        'lat': 52.503,
        'lon': 13.469,
        'departure': at.toUtc().toIso8601String(),
      },
      'mode': 'BUS',
      'headsign': 'the ${formatTime(at, tz: null)}',
      'displayName': '100',
      'tripId': 'trip-$at',
    };

    /// Opens a board of [stopTimes], with [before] and [after] a page away.
    Future<void> openBoard(
      WidgetTester tester,
      List<Map<String, Object?>> stopTimes, {
      List<Map<String, Object?>>? before,
      List<Map<String, Object?>>? after,
    }) async {
      TransitousClient.instance = _clientReturning(
        (request) async => http.Response(
          jsonEncode(switch (request.url.queryParameters['pageCursor']) {
            'EARLIER|1' => {'stopTimes': before},
            'LATER|1' => {'stopTimes': after},
            _ => {
              'stopTimes': stopTimes,
              if (before != null) 'previousPageCursor': 'EARLIER|1',
              if (after != null) 'nextPageCursor': 'LATER|1',
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        ),
      );
      await FavoritesService.saveFavorite(
        _favourite(id: 'a', name: 'Ostkreuz', stopId: 'de-DELFI_stop:42'),
      );
      await _pump(tester);
      await tester.tap(find.text('Ostkreuz'));
      await tester.pumpAndSettle();
    }

    testWidgets('says so when every departure is on another one', (
      tester,
    ) async {
      await openBoard(tester, [leaving(later)]);

      expect(find.textContaining('No departures on '), findsOne);
      expect(
        find.text(
          'These results are for another day: the next departures leave on '
          'Mon 5 Jan.',
        ),
        findsOne,
      );
      // And over the departure itself.
      expect(find.text('Mon 5 Jan'), findsOne);
    });

    testWidgets('says so when there are none at all', (tester) async {
      await openBoard(tester, const []);

      expect(find.textContaining('No departures on '), findsOne);
      expect(find.textContaining('another day'), findsNothing);
      expect(find.byType(DateLabel), findsNothing);
    });

    /// The board from the top: each day's divider and each bus, scrolled to
    /// where there is nothing before it.
    Future<List<String>> listed(WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 2400);
      await tester.pumpAndSettle();
      final position = tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            ),
          )
          .position;
      position.jumpTo(position.minScrollExtent);
      await tester.pumpAndSettle();
      final board = find.byType(CustomScrollView);
      final rows = find.descendant(
        of: board,
        matching: find.textContaining(RegExp(r'^the |Jan$')),
      );
      final texts = [
        for (final row in rows.evaluate())
          (
            tester.getTopLeft(find.byWidget(row.widget)).dy,
            (row.widget as Text).data!,
          ),
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      return [for (final (_, text) in texts) text];
    }

    testWidgets('is said once, where it starts', (tester) async {
      await openBoard(tester, [
        leaving(DateTime(2099, 1, 5, 23, 58)),
        leaving(DateTime(2099, 1, 5, 23, 59)),
        leaving(DateTime(2099, 1, 6)),
        leaving(DateTime(2099, 1, 6, 0, 1)),
      ]);

      expect(await listed(tester), [
        'Mon 5 Jan',
        'the 23:58',
        'the 23:59',
        'Tue 6 Jan',
        'the 00:00',
        'the 00:01',
      ]);
    });

    testWidgets('moves up with earlier departures, and nothing on screen '
        'moves', (tester) async {
      await openBoard(
        tester,
        [leaving(later)],
        before: [
          leaving(DateTime(2099, 1, 4, 23)),
          leaving(DateTime(2099, 1, 5, 4)),
        ],
      );
      final top = tester.getTopLeft(find.text('the 05:12')).dy;
      await tester.tap(find.text('See previous'));
      await tester.pumpAndSettle();

      expect(tester.getTopLeft(find.text('the 05:12')).dy, top);
      expect(await listed(tester), [
        'Sun 4 Jan',
        'the 23:00',
        'Mon 5 Jan',
        'the 04:00',
        'the 05:12',
      ]);
    });

    testWidgets('parts later departures only where one starts', (tester) async {
      await openBoard(
        tester,
        [leaving(later)],
        after: [
          leaving(DateTime(2099, 1, 5, 6)),
          leaving(DateTime(2099, 1, 6, 5)),
        ],
      );
      await tester.tap(find.text('Load more'));
      await tester.pumpAndSettle();

      expect(await listed(tester), [
        'Mon 5 Jan',
        'the 05:12',
        'the 06:00',
        'Tue 6 Jan',
        'the 05:00',
      ]);
    });
  });

  group('paging a board', () {
    /// Every departure board asked for, in order.
    late List<Uri> asked;

    setUp(() {
      asked = [];
      TransitousClient.instance = _clientReturning((request) async {
        asked.add(request.url);
        return http.Response(
          File('test/fixtures/transitous/stoptimes.json').readAsStringSync(),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
    });

    /// A stop whose own id is local, as every pick but a geocoder match's
    /// is: a favourite's 'fav_<micros>', a stop near you 'nearby:<id>'.
    Future<void> openBoard(WidgetTester tester) async {
      await FavoritesService.saveFavorite(
        _favourite(
          id: 'nearby:a',
          name: 'Ostkreuz',
          stopId: 'de-DELFI_stop:42',
        ),
      );
      await _pump(tester);
      await tester.tap(find.text('Ostkreuz'));
      await tester.pumpAndSettle();
    }

    Finder button(String label) => find.ancestor(
      of: find.text(label),
      matching: find.byType(LoadMoreButton),
    );

    void expectSamePageOf(Uri page, Uri first, String cursor) {
      expect(page.queryParameters['pageCursor'], cursor);
      expect(page.queryParameters['stopId'], first.queryParameters['stopId']);
      expect(page.queryParameters['radius'], first.queryParameters['radius']);
    }

    testWidgets('an earlier page asks about the same stop', (tester) async {
      // The reported bug: the page was asked for under the pick's own id,
      // and the server answered 404 "unknown feed id".
      await openBoard(tester);

      await tester.tap(find.text('See previous'));
      await tester.pumpAndSettle();

      expect(asked, hasLength(2));
      expect(asked.first.queryParameters['stopId'], 'de-DELFI_stop:42');
      expectSamePageOf(asked.last, asked.first, 'EARLIER|1786181820');
    });

    testWidgets('a later page asks about the same stop', (tester) async {
      await openBoard(tester);

      await tester.ensureVisible(find.text('Load more'));
      await tester.tap(find.text('Load more'));
      await tester.pumpAndSettle();

      expect(asked, hasLength(2));
      expectSamePageOf(asked.last, asked.first, 'LATER|1786182000');
    });

    testWidgets('"See previous" opens whole on screen', (tester) async {
      // It used to open scrolled most of the way past the top edge, so a
      // tap on the sliver left showing missed it.
      await openBoard(tester);

      final list = tester.getRect(find.byType(CustomScrollView));
      final previous = tester.getRect(button('See previous'));
      expect(previous.top, greaterThanOrEqualTo(list.top));
      expect(previous.bottom, lessThanOrEqualTo(list.bottom));
    });
  });

  group('reordering favourite stations', () {
    Future<void> keep(List<FavoritePlace> favourites) async {
      for (final favourite in favourites) {
        await FavoritesService.saveFavorite(favourite);
      }
      await FavoritesService.reorderFavorites(favourites);
    }

    List<String> stored() => [
      for (final f in FavoritesService.favoritesListenable.value) f.id,
    ];

    Future<void> drag(WidgetTester tester, String text, double dy) async {
      final gesture = await tester.startGesture(
        tester.getCenter(find.text(text)),
      );
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      const steps = 8;
      for (var i = 0; i < steps; i++) {
        await gesture.moveBy(Offset(0, dy / steps));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();
    }

    testWidgets('a long press drags a station into a new order', (
      tester,
    ) async {
      // An address sits between the two stations. This tab does not show it,
      // so the drag must not move it.
      await keep([
        _favourite(id: 'a', name: 'Alexanderplatz', lon: 13.41),
        _favourite(id: 'x', name: 'A street', type: 'ADDRESS', lon: 13.5),
        _favourite(id: 'o', name: 'Ostkreuz', lon: 13.46),
      ]);
      await _pump(tester);

      // Rows are 56 high: past Ostkreuz's middle.
      await drag(tester, 'Alexanderplatz', 70);

      expect(stored(), ['o', 'x', 'a']);
      expect(
        tester.getRect(find.text('Alexanderplatz')).top,
        greaterThan(tester.getRect(find.text('Ostkreuz')).top),
      );
      // Still the search: a drag is not a pick.
      expect(find.byType(LocationSearchBody), findsOne);
    });

    testWidgets('held still instead, it opens the station\'s menu', (
      tester,
    ) async {
      await keep([
        _favourite(id: 'a', name: 'Alexanderplatz', lon: 13.41),
        _favourite(id: 'o', name: 'Ostkreuz', lon: 13.46),
      ]);
      await _pump(tester);

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Alexanderplatz')),
      );
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Edit favourite'), findsOne);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(stored(), ['a', 'o']);
    });
  });
}
