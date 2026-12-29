import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:oktoast/oktoast.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/saved_place.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/location_search_screen.dart';
import 'package:transportia/screens/timetables_screen.dart';
import 'package:transportia/services/favorites_service.dart';
import 'package:transportia/services/place_zone_service.dart';
import 'package:transportia/services/saved_places_service.dart';
import 'package:transportia/services/transitous_geocode_service.dart';
import 'package:transportia/utils/time_utils.dart';
import 'package:transportia/widgets/error_notice.dart';
import 'package:transportia/widgets/nearby_departures_section.dart';
import 'package:transportia/widgets/time_selection_overlay.dart';

import '../support/phone_zone.dart';

/// Saturday evening.
final DateTime _now = DateTime(2026, 12, 26, 17, 5);
final DateTime _later = DateTime(2026, 12, 26, 19, 40);
final DateTime _tomorrow = DateTime(2026, 12, 27, 9, 27);

const String _alexId = 'de-DELFI_de:11000:900100003';
const String _hbfId = 'de-DELFI_de:11000:900003201';

TransitousLocationSuggestion _stop(String name, String? stopId) =>
    TransitousLocationSuggestion(
      id: 'pick-$name',
      name: name,
      lat: 52.52,
      lon: 13.41,
      type: 'STOP',
      stopId: stopId,
    );

TransitousLocationSuggestion _alex() => _stop('Alexanderplatz', _alexId);
TransitousLocationSuggestion _hbf() => _stop('Hauptbahnhof', _hbfId);

/// A departure board asked for, answered when a test says so.
class _Asked {
  _Asked(this.url);

  final Uri url;
  final Completer<http.Response> response = Completer();

  String? get stopId => url.queryParameters['stopId'];
  String? get cursor => url.queryParameters['pageCursor'];

  /// Null for now.
  DateTime? get time => switch (url.queryParameters['time']) {
    null => null,
    final time => DateTime.parse(time).toLocal(),
  };

  /// Buses leaving [at], each headed for the time it leaves.
  void answer(
    List<DateTime> at, {
    String? earlier,
    String? later,
    String? tz,
  }) => response.complete(
    _json({
      'stopTimes': [
        for (final time in at)
          {
            'place': {
              'name': 'Alexanderplatz',
              'lat': 52.52,
              'lon': 13.41,
              'tz': ?tz,
              'departure': time.toUtc().toIso8601String(),
            },
            'mode': 'BUS',
            'headsign': 'the ${formatTime(time, tz: null)}',
            'displayName': '100',
            'tripId': 'trip-$time',
          },
      ],
      'previousPageCursor': ?earlier,
      'nextPageCursor': ?later,
    }),
  );

  void fail() => response.complete(http.Response('upstream is down', 502));
}

http.Response _json(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json'},
);

NearbySectionBuilder _noNearby(LatLng? center) =>
    (buildRow, buildMessage) => const SizedBox.shrink();

late List<_Asked> _asked;

/// What the geocoder knows, by name.
late List<Map<String, Object?>> _geocoded;

/// What leaves next, where that is asked for the time zone alone.
late List<Map<String, Object?>> _zoned;

Future<void> _pump(
  WidgetTester tester, {
  TransitousLocationSuggestion? stop,
}) async {
  tester.view.physicalSize = const Size(420, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('flutter.baseflow.com/permissions/methods'),
    (call) async => switch (call.method) {
      'checkPermissionStatus' => 0,
      'requestPermissions' => <int, int>{},
      _ => null,
    },
  );
  await tester.pumpWidget(
    OKToast(
      child: ChangeNotifierProvider<ThemeProvider>(
        create: (_) => ThemeProvider(),
        child: CupertinoApp(
          home: TimetablesScreen(
            initialStop: stop,
            buildNearby: _noNearby,
            clock: () => _now,
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
}

/// A few frames: a board still loading shimmers, so there is no settling.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// Picks [selection] in the time sheet, opened from the board.
Future<void> _pick(WidgetTester tester, TimeSelection selection) async {
  await tester.tap(find.bySemanticsLabel(RegExp('^Departures from')));
  await _settle(tester);
  final sheet = find.byType(TimeSelectionOverlay);
  tester
      .widget<TimeSelectionOverlay>(sheet)
      .answer(tester.element(sheet), selection);
  await _settle(tester);
}

TimeSelection _at(DateTime time) =>
    TimeSelection(dateTime: time, isArriveBy: false);

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await _settle(tester);
}

Future<void> _remember(List<TransitousLocationSuggestion> stops) =>
    SavedPlacesService.savePlaces(
      bucket: SavedPlacesBucket.timetable,
      places: [
        for (final (i, stop) in stops.indexed)
          SavedPlace(
            name: stop.name,
            type: 'STOP',
            lat: 52.5 + i / 100,
            lon: stop.lon,
            stopId: stop.stopId,
            importance: SavedPlacesService.initialImportance,
          ),
      ],
    );

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    FavoritesService.favoritesListenable.value = const [];
    _asked = [];
    _geocoded = const [];
    _zoned = const [];
    PlaceZoneService.forgetAsked();
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient((request) async {
        if (request.url.path.contains('geocode')) return _json(_geocoded);
        // Which time zone the stop is in, for one that came without.
        if (request.url.queryParameters['n'] == '1') {
          return _json({'stopTimes': _zoned});
        }
        final asked = _Asked(request.url);
        _asked.add(asked);
        return asked.response.future;
      }),
    );
  });

  tearDown(() => TransitousClient.instance = TransitousClient());

  group('picking a time', () {
    testWidgets('loads its departures at once', (tester) async {
      await _pump(tester, stop: _alex());
      expect(_asked.single.time, isNull);
      _asked.single.answer([_now]);
      await _settle(tester);
      expect(find.text('Now'), findsOne);
      expect(find.text('Search'), findsNothing);

      await _pick(tester, _at(_later));

      expect(find.text('Today 19:40'), findsOne);
      expect(find.text('the 17:05'), findsNothing, reason: 'of the old time');
      expect(_asked, hasLength(2));
      expect(_asked.last.stopId, _alexId);
      expect(_asked.last.time, _later);
      expect(_asked.last.cursor, isNull);
      _asked.last.answer([_later]);
      await _settle(tester);
      expect(find.text('the 19:40'), findsOne);
    });

    testWidgets('names the day of one on another day', (tester) async {
      await _pump(tester, stop: _alex());
      _asked.single.answer([_now]);

      await _pick(tester, _at(_tomorrow));
      expect(find.text('Tomorrow 09:27'), findsOne);
      _asked.last.answer([_tomorrow]);
      await _settle(tester);

      await _pick(tester, _at(DateTime(2026, 12, 30, 9, 27)));
      expect(find.text('Wed 30 Dec 09:27'), findsOne);
      _asked.last.answer(const []);
      await _settle(tester);
    });

    testWidgets('goes back to now, and loads now anew when it is on it', (
      tester,
    ) async {
      await _pump(tester, stop: _alex());
      _asked.single.answer([_now]);
      await _pick(tester, _at(_later));
      _asked.last.answer([_later]);

      await _pick(tester, TimeSelection.now());
      expect(_asked, hasLength(3));
      expect(_asked.last.time, isNull);
      _asked.last.answer([_now]);
      await _settle(tester);
      expect(find.text('the 17:05'), findsOne);

      await _pick(tester, TimeSelection.now());
      expect(_asked, hasLength(4));
      _asked.last.answer([_now]);
      await _settle(tester);
    });

    testWidgets('closing the sheet without one loads nothing', (tester) async {
      await _pump(tester, stop: _alex());
      _asked.single.answer([_now]);
      await _settle(tester);

      await tester.tap(find.bySemanticsLabel(RegExp('^Departures from')));
      await _settle(tester);
      await _back(tester);

      expect(_asked, hasLength(1));
      expect(find.text('the 17:05'), findsOne);
    });

    testWidgets('twice in a row shows the last, however the answers arrive', (
      tester,
    ) async {
      await _pump(tester, stop: _alex());
      await _pick(tester, _at(_later));
      await _pick(tester, _at(_tomorrow));
      expect(_asked, hasLength(3));

      _asked[2].answer([_tomorrow]);
      await _settle(tester);
      _asked[1].answer([_later]);
      _asked[0].fail();
      await _settle(tester);

      expect(find.text('the 09:27'), findsOne);
      expect(find.text('the 19:40'), findsNothing);
      expect(find.byType(ErrorNotice), findsNothing);
    });

    testWidgets('leaves the pages of the old time behind', (tester) async {
      await _pump(tester, stop: _alex());
      _asked.single.answer([_now], later: 'LATER|now');
      await _settle(tester);
      await tester.tap(find.text('Load more'));
      await tester.pump();
      expect(_asked.last.cursor, 'LATER|now');

      await _pick(tester, _at(_tomorrow));
      final (oldPage, board) = (_asked[1], _asked[2]);
      expect(board.cursor, isNull);
      board.answer([_tomorrow], later: 'LATER|tomorrow');
      await _settle(tester);
      oldPage.answer([_later], later: 'LATER|now 2');
      await _settle(tester);
      expect(find.text('the 19:40'), findsNothing);

      await tester.tap(find.text('Load more'));
      await tester.pump();
      expect(_asked.last.cursor, 'LATER|tomorrow');
      expect(_asked.last.time, _tomorrow);
      _asked.last.answer([_tomorrow.add(const Duration(minutes: 3))]);
      await _settle(tester);
      expect(find.text('the 09:30'), findsOne);
    });

    testWidgets('moves the notice about another day along', (tester) async {
      await _pump(tester, stop: _alex());
      _asked.single.answer([DateTime(2026, 12, 27, 4, 31)]);
      await _settle(tester);
      expect(find.text('No departures on Sat 26 Dec after 17:05'), findsOne);

      await _pick(tester, _at(_tomorrow));
      expect(find.textContaining('No departures on'), findsNothing);
      _asked.last.answer([DateTime(2026, 12, 28, 4, 31)]);
      await _settle(tester);
      expect(find.text('No departures on Sun 27 Dec after 09:27'), findsOne);
    });

    testWidgets('that fails to load can be tried again', (tester) async {
      await _pump(tester, stop: _alex());
      _asked.single.answer([_now]);
      await _pick(tester, _at(_tomorrow));
      _asked.last.fail();
      await _settle(tester);
      expect(find.byType(ErrorNotice), findsOne);
      expect(find.text('Tomorrow 09:27'), findsOne);

      await tester.tap(find.text('Try again'));
      await _settle(tester);

      expect(_asked.last.time, _tomorrow);
      _asked.last.answer([_tomorrow]);
      await _settle(tester);
      expect(find.text('the 09:27'), findsOne);
      expect(find.byType(ErrorNotice), findsNothing);
    });
  });

  group('a new stop starts at now', () {
    Future<void> openAtTomorrow(WidgetTester tester) async {
      await _pump(tester, stop: _alex());
      _asked.single.answer([_now]);
      await _pick(tester, _at(_tomorrow));
      _asked.last.answer([_tomorrow]);
      await _settle(tester);
    }

    void expectNowAt(String stopId) {
      expect(find.text('Now'), findsOne);
      expect(_asked.last.stopId, stopId);
      expect(_asked.last.time, isNull);
    }

    testWidgets('after the last one was cleared', (tester) async {
      await _remember([_hbf()]);
      await openAtTomorrow(tester);

      await tester.tap(find.bySemanticsLabel('Clear stop'));
      await _settle(tester);
      expect(find.byType(LocationSearchBody), findsOne);
      expect(find.text('Alexanderplatz'), findsNothing);
      await tester.tap(find.text('Hauptbahnhof'));
      await _settle(tester);

      expectNowAt(_hbfId);
      _asked.last.answer([_now]);
      await _settle(tester);
    });

    testWidgets('picked from its name', (tester) async {
      await _remember([_hbf()]);
      await openAtTomorrow(tester);

      await tester.tap(find.text('Alexanderplatz'));
      await _settle(tester);
      await tester.tap(find.text('Hauptbahnhof'));
      await _settle(tester);

      expect(find.byType(LocationSearchBody), findsNothing);
      expectNowAt(_hbfId);
      _asked.last.answer([_now]);
      await _settle(tester);
      expect(find.text('the 17:05'), findsOne);

      // Remembered by the search, and only there.
      final places = await SavedPlacesService.loadPlaces(
        bucket: SavedPlacesBucket.timetable,
      );
      expect(places.single.name, 'Hauptbahnhof');
      expect(
        places.single.importance,
        SavedPlacesService.initialImportance +
            SavedPlacesService.importanceStep,
      );
    });

    testWidgets('handed over from the map', (tester) async {
      await openAtTomorrow(tester);
      // The search over the board gives way as well.
      await tester.tap(find.text('Alexanderplatz'));
      await _settle(tester);

      await _pump(tester, stop: _hbf());

      expect(find.byType(LocationSearchBody), findsNothing);
      expect(find.text('Hauptbahnhof'), findsOne);
      expectNowAt(_hbfId);
      _asked.last.answer([_now]);
      await _settle(tester);
    });

    testWidgets('and an answer for the last one is dropped', (tester) async {
      await _pump(tester, stop: _alex());
      await _pump(tester, stop: _hbf());
      _asked.last.answer([_now]);
      await _settle(tester);
      _asked.first.answer([_later]);
      await _settle(tester);

      expect(find.text('the 17:05'), findsOne);
      expect(find.text('the 19:40'), findsNothing);
    });
  });

  group('tapping the stop', () {
    EditableText field(WidgetTester tester) =>
        tester.widget<EditableText>(find.byType(EditableText));

    testWidgets('searches for another, its name filled in and selected', (
      tester,
    ) async {
      await _pump(tester, stop: _alex());
      _asked.single.answer([_now]);
      await _settle(tester);
      expect(find.byType(EditableText), findsNothing);

      await tester.tap(find.text('Alexanderplatz'));
      await _settle(tester);

      final controller = field(tester).controller;
      expect(controller.text, 'Alexanderplatz');
      expect(controller.selection.textInside(controller.text), controller.text);
      expect(field(tester).focusNode.hasFocus, isTrue);
      expect(find.text('the 17:05'), findsNothing);
      expect(find.bySemanticsLabel('Clear stop'), findsNothing);
    });

    testWidgets('and going back finds the board as it was', (tester) async {
      await _pump(tester, stop: _alex());
      _asked.single.answer([_now]);
      await _pick(tester, _at(_tomorrow));
      _asked.last.answer([
        for (var i = 0; i < 30; i++) _tomorrow.add(Duration(minutes: i)),
      ]);
      await _settle(tester);
      ScrollPosition position() => tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            ),
          )
          .position;
      position().jumpTo(700);
      await tester.pump();

      await tester.tap(find.text('Alexanderplatz'));
      await _settle(tester);
      await tester.enterText(find.byType(EditableText), 'Ha');
      await _settle(tester);
      await _back(tester);

      expect(find.byType(LocationSearchBody), findsNothing);
      expect(find.text('Alexanderplatz'), findsOne);
      expect(find.text('Tomorrow 09:27'), findsOne);
      expect(position().pixels, 700);
      expect(_asked, hasLength(2), reason: 'nothing is loaded again');

      // The next back clears the stop, as without the search in between.
      await _back(tester);
      expect(find.byType(LocationSearchBody), findsOne);
      expect(field(tester).controller.text, isEmpty);
    });

    testWidgets('while its departures load finds them there on back', (
      tester,
    ) async {
      await _pump(tester, stop: _alex());
      await tester.tap(find.text('Alexanderplatz'));
      await _settle(tester);
      _asked.single.answer([_now]);
      await _settle(tester);
      expect(find.byType(LocationSearchBody), findsOne);

      await _back(tester);

      expect(find.text('the 17:05'), findsOne);
    });
  });

  group('a place that names no stop yet', () {
    testWidgets('is looked up, and its stop asked about', (tester) async {
      _geocoded = [
        {
          'type': 'STOP',
          'id': _alexId,
          'name': 'Alexanderplatz',
          'lat': 52.52,
          'lon': 13.41,
          'tokens': <Object>[],
          'areas': <Object>[],
          'score': 1.0,
        },
      ];
      await _pump(tester, stop: _stop('52.52, 13.41', null));

      expect(_asked.single.stopId, _alexId);
      expect(find.text('Alexanderplatz'), findsOne);
      _asked.single.answer([_now]);
      await _settle(tester);
      expect(find.text('the 17:05'), findsOne);
    });

    testWidgets('and has none goes back to the search', (tester) async {
      await _pump(tester, stop: _stop('52.52, 13.41', null));

      expect(_asked, isEmpty);
      expect(find.byType(LocationSearchBody), findsOne);
      expect(find.text('Please select a stop from the list'), findsOne);
      // The toast closes itself; its own timer outlasts it.
      await tester.pump(const Duration(days: 2));
    });
  });

  testWidgets('the stop and the time are read out as buttons', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, stop: _alex());
    _asked.single.answer([_now]);
    await _settle(tester);

    expect(
      tester.getSemantics(find.bySemanticsLabel('Alexanderplatz')),
      matchesSemantics(
        label: 'Alexanderplatz',
        hint: 'Change stop',
        isButton: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel(RegExp('^Departures from'))),
      matchesSemantics(
        label: 'Departures from\nNow',
        isButton: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Clear stop')),
      matchesSemantics(label: 'Clear stop', isButton: true, hasTapAction: true),
    );
    semantics.dispose();
  });

  group('a stop in New York that came without a time zone, on a phone in '
      'Germany', () {
    usePhoneZone('Europe/Berlin');

    const newYork = 'America/New_York';
    final noonInGermany = DateTime.utc(2026, 12, 26, 11);

    testWidgets('has it from its first departures', (tester) async {
      await _pump(tester, stop: _stop('Penn Station', 'us-Amtrak_NYP'));
      _asked.single.answer([_now], tz: newYork);
      await _settle(tester);

      await tester.tap(find.text('Now'));
      await tester.pumpAndSettle();
      expect(find.text('GMT-5'), findsOne);
    });

    testWidgets('counts a time picked before they came there, and asks for '
        'that', (tester) async {
      _zoned = [
        {
          'place': {'name': 'Penn', 'lat': 52.52, 'lon': 13.41, 'tz': newYork},
        },
      ];
      await _pump(tester, stop: _stop('Penn Station', 'us-Amtrak_NYP'));
      await _pick(
        tester,
        TimeSelection(dateTime: noonInGermany, isArriveBy: false),
      );
      await _settle(tester);

      expect(find.textContaining('12:00 GMT-5'), findsOne);
      expect(_asked.last.time, DateTime.utc(2026, 12, 26, 17).toLocal());
      for (final asked in _asked) {
        asked.answer([_now], tz: newYork);
      }
      await _settle(tester);
    });
  });
}
