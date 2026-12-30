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
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/itinerary_detail_screen.dart';
import 'package:transportia/screens/shared_trip_screen.dart';
import 'package:transportia/utils/trip_link.dart';

final _trip = File('test/fixtures/transitous/trip.json').readAsStringSync();
final _rental = File(
  'test/fixtures/transitous/plan_itinerary_rental.json',
).readAsStringSync();

/// Answers `/refresh-itinerary` with [status], recording where each request
/// went. 200 answers with [answer], or the captured trip.
List<Uri> _serve({int status = 200, String? answer}) {
  final requests = <Uri>[];
  TransitousClient.instance = TransitousClient(
    httpClient: MockClient((request) async {
      if (request.url.path.endsWith('/refresh-itinerary')) {
        requests.add(request.url);
        return status == 200
            ? http.Response(
                answer ?? _trip,
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              )
            : http.Response(
                '{"error":"Failed to decode itinerary-id"}',
                status,
              );
      }
      return http.Response('{}', 200);
    }),
  );
  return requests;
}

Future<void> _pump(WidgetTester tester, TripLink link) async {
  tester.view.physicalSize = const Size(400, 860);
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
        home: const SizedBox.expand(),
        pageRouteBuilder: <T>(settings, builder) =>
            ScreenRoute<T>(settings: settings, builder: builder),
      ),
    ),
  );
  unawaited(
    tester
        .element(find.byType(SizedBox).first)
        .open(SharedTripScreen(link: link)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// Lets the request run outside the fake clock, then the screen react.
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  tearDown(() => TransitousClient.instance = TransitousClient());

  testWidgets('a link from the rider\'s server is read there straight away', (
    tester,
  ) async {
    final requests = _serve(status: 400);
    await _pump(
      tester,
      const TripLink(itineraryId: 'abc', host: 'api.transitous.org'),
    );
    await _settle(tester);

    expect(requests.single.host, 'api.transitous.org');
    expect(requests.single.queryParameters['itineraryId'], 'abc');
    expect(find.textContaining('This trip is from'), findsNothing);
  });

  testWidgets('a link from another server asks before any request', (
    tester,
  ) async {
    final requests = _serve();
    await _pump(
      tester,
      const TripLink(itineraryId: 'abc', host: 'motis.example'),
    );
    await _settle(tester);

    expect(find.text('This trip is from motis.example'), findsOneWidget);
    expect(requests, isEmpty);
  });

  testWidgets('agreeing reads the trip on the server that planned it', (
    tester,
  ) async {
    final requests = _serve(status: 400);
    await _pump(
      tester,
      const TripLink(itineraryId: 'abc', host: 'motis.example'),
    );
    await tester.tap(find.text('Open with motis.example'));
    await _settle(tester);

    expect(requests.single.host, 'motis.example');
  });

  testWidgets('declining reads it on the rider\'s own server', (tester) async {
    final requests = _serve(status: 400);
    await _pump(
      tester,
      const TripLink(itineraryId: 'abc', host: 'motis.example'),
    );
    await tester.tap(find.text('Try api.transitous.org instead'));
    await _settle(tester);

    expect(requests.single.host, 'api.transitous.org');
    // Failing there, the planning server is still offered.
    expect(find.text('Open with motis.example'), findsOneWidget);
  });

  testWidgets('an id the server cannot read says so, and can be retried', (
    tester,
  ) async {
    final requests = _serve(status: 400);
    await _pump(tester, const TripLink(itineraryId: 'abc'));
    await _settle(tester);

    expect(
      find.text("This link doesn't hold a trip api.transitous.org can read."),
      findsOneWidget,
    );
    await tester.tap(find.text('Try again'));
    await _settle(tester);
    expect(requests, hasLength(2));
  });

  testWidgets('a readable trip gives way to the trip itself', (tester) async {
    _serve();
    await _pump(tester, const TripLink(itineraryId: 'abc'));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(SharedTripScreen), findsNothing);
  });

  /// Opens the captured journey with a shared scooter from [host]'s link.
  Future<Uri> openRental(WidgetTester tester, {String? host}) async {
    final requests = _serve(answer: _rental);
    final id = (jsonDecode(_rental) as Map<String, dynamic>)['id'] as String;
    await _pump(tester, TripLink(itineraryId: id, host: host));
    if (host != null) await tester.tap(find.text('Open with $host'));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 1));
    // The id goes to the server as it came.
    expect(requests.single.queryParameters['itineraryId'], id);
    return requests.single;
  }

  testWidgets('a shared scooter is looked for no further than it was planned', (
    tester,
  ) async {
    final sent = (await openRental(tester)).queryParameters;

    // 17 minutes with the walks to and from it, and five more.
    expect(sent['maxPreTransitTime'], '1320');
    expect(sent['maxPostTransitTime'], '7200');
    expect(find.byType(SharedTripScreen), findsNothing);
    expect(find.byType(ItineraryDetailScreen), findsOneWidget);
  });

  testWidgets('also on the server that planned it', (tester) async {
    final request = await openRental(tester, host: 'motis.example');
    expect(request.host, 'motis.example');
    expect(request.queryParameters['maxPreTransitTime'], '1320');
  });

  testWidgets('an id the app cannot read still opens, looked for as far as '
      'the server allows', (tester) async {
    final requests = _serve();
    await _pump(tester, const TripLink(itineraryId: 'abc'));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 1));

    final sent = requests.single.queryParameters;
    expect(sent['itineraryId'], 'abc');
    expect(sent['maxPreTransitTime'], '7200');
    expect(sent['maxPostTransitTime'], '7200');
    expect(find.byType(ItineraryDetailScreen), findsOneWidget);
  });
}
