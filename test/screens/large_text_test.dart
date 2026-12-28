import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/results_view.dart';
import 'package:transportia/models/routing_params.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/models/stop_time.dart';
import 'package:transportia/models/tapped_place.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/providers/backend_provider.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/appearance_screen.dart';
import 'package:transportia/screens/itinerary_detail_screen.dart';
import 'package:transportia/screens/itinerary_list_screen.dart';
import 'package:transportia/screens/location_settings_screen.dart';
import 'package:transportia/screens/saved_trips_screen.dart';
import 'package:transportia/screens/settings_screen.dart';
import 'package:transportia/screens/timetables_screen.dart';
import 'package:transportia/services/favorites_service.dart';
import 'package:transportia/services/saved_trips_service.dart';
import 'package:transportia/services/transitous_geocode_service.dart';
import 'package:transportia/services/transitous_map_service.dart';
import 'package:transportia/theme/readable_text_scaler.dart';
import 'package:transportia/widgets/custom_app_bar.dart';
import 'package:transportia/widgets/error_notice.dart';
import 'package:transportia/widgets/map/long_press_selection_modal.dart';
import 'package:transportia/widgets/map/place_selection_modal.dart';
import 'package:transportia/widgets/map/stop_selection_modal.dart';
import 'package:transportia/widgets/share_trip_sheet.dart';
import 'package:transportia/widgets/time_selection_overlay.dart';

import '../support/bottom_card_host.dart';
import '../support/real_fonts.dart';
import '../support/trip_plans_fixture.dart';

/// A narrow phone, where large text runs out of room first.
const Size _kNarrowPhone = Size(360, 760);

/// Android's largest text size, and a common step up from the normal one.
const List<double> _kSettings = [1.3, 2];

/// Before the trips of the plans fixture.
final DateTime _evening = DateTime.utc(2026, 12, 4, 19);

String _fixture(String name) =>
    File('test/fixtures/transitous/$name.json').readAsStringSync();

SavedTrip _trip(int plan) => SavedTrip.fromItinerary(
  itinerary: [tripPlanA(), tripPlanB(), tripPlanC()][plan],
  fromName: 'Alexanderplatz',
  toName: 'Augustusplatz, Leipzig',
);

TransitousLocationSuggestion _place(String name, double lat, double lon) =>
    TransitousLocationSuggestion(
      id: name,
      name: name,
      lat: lat,
      lon: lon,
      type: 'PLACE',
    );

/// Pumps [home], or a blank screen with [open] over it, in the app's own
/// text scaling at [setting]. A layout that overflows fails the test on its
/// own.
Future<void> _pump(
  WidgetTester tester,
  double setting, {
  Widget? home,
  Openable<Object>? open,
}) async {
  tester.view.physicalSize = _kNarrowPhone;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = setting;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  // No position to be had.
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('flutter.baseflow.com/permissions/methods'),
    (call) async => switch (call.method) {
      'checkPermissionStatus' => 0,
      'requestPermissions' => <int, int>{},
      _ => null,
    },
  );
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => BackendProvider()),
      ],
      child: CupertinoApp(
        theme: const CupertinoThemeData(
          textTheme: CupertinoTextThemeData(
            textStyle: TextStyle(fontFamily: 'Roboto', fontSize: 14),
          ),
        ),
        builder: (_, child) => ReadableTextScale(child: child!),
        home: home ?? const SizedBox.expand(),
      ),
    ),
  );
  if (open != null) {
    unawaited(tester.element(find.byType(SizedBox).first).open(open));
  }
  // Not pumpAndSettle: a live result pulses for as long as it shows.
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 250));
  }
}

void main() {
  setUpAll(loadRealFonts);
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    SavedTripsService.forgetLoaded();
    SavedTripsService.savedTripsListenable.value = const [];
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient(
        (request) async => request.url.path.endsWith('/plan')
            ? http.Response.bytes(
                utf8.encode(_fixture('plan_journey_graph')),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              )
            : http.Response('{}', 500),
      ),
    );
  });
  tearDown(() => TransitousClient.instance = TransitousClient());

  for (final setting in _kSettings) {
    group('at ${(setting * 100).round()}%, nothing overflows:', () {
      testWidgets('the search card', (tester) async {
        await _pump(
          tester,
          setting,
          home: const BottomCardHost(
            from: 'Alexanderplatz',
            to: 'Augustusplatz, Leipzig',
            asPage: true,
          ),
        );
        expect(find.text('Search'), findsOneWidget);
      });

      testWidgets('results, as a list and in the Mesh', (tester) async {
        final params = RoutingParams(
          from: _place('Wildau', 52.32, 13.63),
          to: _place('Lindau', 47.54, 9.68),
          time: TimeSelection(
            dateTime: DateTime.utc(2026, 10, 24, 5),
            isArriveBy: false,
          ),
        );
        await _pump(tester, setting, open: ItineraryListScreen(params: params));
        expect(find.text('Search results'), findsOneWidget);
        await _pump(
          tester,
          setting,
          open: ItineraryListScreen(
            params: params,
            initialView: ResultsView.graph,
          ),
        );
      });

      testWidgets('an itinerary with other plans', (tester) async {
        final trip = _trip(0);
        await SavedTripsService.saveTrip(trip);
        for (final plan in [1, 2]) {
          await SavedTripsService.saveTrip(_trip(plan), into: trip.group);
        }
        final main = (await SavedTripsService.getSavedTrips()).firstWhere(
          (plan) => plan.isMainPlan,
        );
        await _pump(
          tester,
          setting,
          open: ItineraryDetailScreen(
            itinerary: main.itinerary,
            savedTrip: main,
            now: _evening,
          ),
        );
        for (var i = 0; i < 5; i++) {
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, -500),
          );
          await tester.pump(const Duration(milliseconds: 300));
        }
      });

      testWidgets('saved trips', (tester) async {
        final trip = _trip(0);
        await SavedTripsService.saveTrip(trip);
        await SavedTripsService.saveTrip(_trip(1), into: trip.group);
        await _pump(tester, setting, home: SavedTripsScreen(now: _evening));
        expect(find.text('Saved trips'), findsOneWidget);
      });

      for (final (name, screen) in [
        ('settings', const SettingsScreen()),
        ('timetables', const TimetablesScreen()),
      ]) {
        testWidgets('$name tab', (tester) async {
          await _pump(tester, setting, home: screen);
        });
      }

      testWidgets('a departure board at a time on another day', (tester) async {
        await _pump(
          tester,
          setting,
          home: TimetablesScreen(
            clock: () => DateTime(2026, 9, 24, 14, 7),
            initialStop: TransitousLocationSuggestion(
              id: 'alex',
              name: 'S+U Alexanderplatz Bhf (Berlin)',
              lat: 52.52,
              lon: 13.41,
              type: 'STOP',
              stopId: 'de-DELFI_de:11000:900100003',
            ),
          ),
        );
        await tester.tap(find.text('Now'));
        await tester.pump(const Duration(milliseconds: 500));
        final sheet = find.byType(TimeSelectionOverlay);
        tester
            .widget<TimeSelectionOverlay>(sheet)
            .answer(
              tester.element(sheet),
              TimeSelection(
                dateTime: DateTime(2026, 9, 30, 19, 40),
                isArriveBy: false,
              ),
            );
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 250));
        }
        expect(find.text('Wed 30 Sep 19:40'), findsOneWidget);
        expect(find.byType(ErrorNotice), findsOneWidget);
      });

      testWidgets('settings pages', (tester) async {
        await _pump(tester, setting, open: const AppearanceScreen());
        await _pump(tester, setting, open: const LocationSettingsScreen());
      });

      testWidgets('sheets', (tester) async {
        await _pump(
          tester,
          setting,
          open: ShareTripSheet(
            itinerary: tripPlanA(),
            fromName: 'Alexanderplatz',
            toName: 'Augustusplatz, Leipzig',
            share: (_, {subject}) async {},
            addToCalendar: (_) async => true,
          ),
        );
        await _pump(
          tester,
          setting,
          open: TimeSelectionOverlay(
            currentSelection: TimeSelection(
              dateTime: DateTime(2026, 9, 24, 14, 30),
              isArriveBy: false,
            ),
            now: DateTime(2026, 9, 24, 14, 7),
            endTz: null,
            startTz: null,
          ),
        );
      });

      testWidgets('cards over the map', (tester) async {
        await _pump(
          tester,
          setting,
          home: StopSelectionModal(
            stop: const MapStop(
              id: 'alex',
              name: 'S+U Alexanderplatz Bhf (Berlin)',
              lat: 52.52,
              lon: 13.41,
            ),
            stopTimes: StopTimesResponse.fromJson(
              jsonDecode(_fixture('stoptimes')) as Map<String, dynamic>,
            ).stopTimes,
            isLoading: false,
            errorMessage: null,
            onSelectFrom: () {},
            onSelectTo: () {},
            onStopTimeTap: (_) {},
            onViewTimetable: () {},
            onDismissRequested: () {},
            onClosed: () {},
            isClosing: false,
          ),
        );
        await _pump(
          tester,
          setting,
          home: LongPressSelectionModal(
            latLng: const LatLng(52.5183, 13.4158),
            onSelectFrom: () {},
            onSelectTo: () {},
            onDismissRequested: () {},
            onClosed: () {},
            isClosing: false,
          ),
        );
        await _pump(
          tester,
          setting,
          home: PlaceSelectionModal(
            place: TappedPlace.favourite(
              FavoritePlace(
                id: 'fav_tower',
                name: 'Berliner Fernsehturm am Alexanderplatz',
                label: 'Where we meet on Saturdays',
                lat: 52.5208,
                lon: 13.4094,
                iconName: 'lucide:star',
                addedAt: DateTime.utc(2026),
              ),
            ),
            details: null,
            isLoading: false,
            onSelectFrom: () {},
            onSelectTo: () {},
            onDismissRequested: () {},
            onClosed: () {},
            isClosing: false,
          ),
        );
        expect(find.text('Where we meet on Saturdays'), findsOne);
      });
    });
  }

  testWidgets('a bar\'s title keeps clear of what is beside it', (
    tester,
  ) async {
    await _pump(
      tester,
      2,
      home: const Align(
        alignment: Alignment.topCenter,
        child: CustomAppBar(
          title: 'Itinerary details',
          trailing: SizedBox(key: ValueKey('actions'), width: 84, height: 40),
        ),
      ),
    );

    // As drawn, not as laid out: the title is shrunk to fit.
    final title = tester.getRect(find.text('Itinerary details'));
    expect(
      title.left,
      greaterThanOrEqualTo(tester.getRect(find.text('Back')).right),
    );
    expect(
      title.right,
      lessThanOrEqualTo(
        tester.getRect(find.byKey(const ValueKey('actions'))).left,
      ),
    );
  });
}
