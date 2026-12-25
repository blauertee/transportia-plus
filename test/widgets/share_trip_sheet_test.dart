import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/utils/app_log.dart';
import 'package:transportia/utils/itinerary_calendar_event.dart';
import 'package:transportia/widgets/share_trip_sheet.dart';

import '../support/plan_fixtures.dart';

const _id = 'CmEh+w/UoXI9CSkA=';

Itinerary _trip({String? id}) => Itinerary.fromJson({
  ...planItineraryJson(departure: DateTime(2026, 10, 2, 16, 20)),
  'id': ?id,
});

class _Shared {
  final texts = <String>[];
  final subjects = <String?>[];
  final events = <CalendarEvent>[];
  late VoidCallback open;
  var noCalendarApp = 0;

  /// What the fake calendar answers: whether an app took the entry.
  var calendarTakes = true;

  Future<void> share(String text, {String? subject}) async {
    texts.add(text);
    subjects.add(subject);
  }

  Future<bool> addToCalendar(CalendarEvent event) async {
    events.add(event);
    return calendarTakes;
  }
}

Future<_Shared> _pump(
  WidgetTester tester,
  Itinerary itinerary, {
  bool withCalendar = true,
  bool calendarTakes = true,
  Future<String?>? linkId,
}) async {
  final shared = _Shared()..calendarTakes = calendarTakes;
  await tester.pumpWidget(
    ChangeNotifierProvider<ThemeProvider>(
      create: (_) => ThemeProvider(),
      child: WidgetsApp(
        color: const Color(0xFF000000),
        localizationsDelegates: const [
          DefaultWidgetsLocalizations.delegate,
          DefaultCupertinoLocalizations.delegate,
        ],
        onGenerateRoute: (settings) => PageRouteBuilder<void>(
          settings: settings,
          pageBuilder: (_, _, _) => const SizedBox.expand(),
        ),
      ),
    ),
  );
  shared.open = () => tester
      .element(find.byType(SizedBox).first)
      .open(
        ShareTripSheet(
          itinerary: itinerary,
          linkId: linkId,
          share: shared.share,
          addToCalendar: withCalendar ? shared.addToCalendar : null,
          onNoCalendarApp: () => shared.noCalendarApp++,
        ),
      );
  shared.open();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return shared;
}

/// Taps, then lets the row's press highlight run out.
Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(find.text(label), warnIfMissed: false);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  // Once faded out, the sheet is gone.
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets('says which day the trip is on', (tester) async {
    await _pump(tester, _trip(id: _id));
    expect(find.textContaining('Fri 2 Oct · 16:20'), findsOne);
  });

  testWidgets('the app link is an https link to the share page', (
    tester,
  ) async {
    final shared = await _pump(tester, _trip(id: _id));
    await _tap(tester, 'App link');

    // https, so a messenger shows it as a link at all.
    final link = Uri.parse(shared.texts.single);
    expect(link.scheme, 'https');
    expect(link.host, 'blauertee.github.io');
    expect(link.path, '/fw/');
    expect(link.queryParameters['itineraryId'], _id);
    expect(link.queryParameters['host'], 'api.transitous.org');
    expect(find.byType(ShareTripSheet), findsNothing, reason: 'closed');
  });

  testWidgets('the app and web links are different links', (tester) async {
    final shared = await _pump(tester, _trip(id: _id));
    await _tap(tester, 'App link');
    shared.open();
    await tester.pump(const Duration(milliseconds: 300));
    await _tap(tester, 'Web link');

    expect(Uri.parse(shared.texts.first).host, 'blauertee.github.io');
    // Straight to the MOTIS web app, not through the share page.
    expect(Uri.parse(shared.texts.last).host, 'api.transitous.org');
  });

  testWidgets('the web link opens on the rider\'s server', (tester) async {
    final shared = await _pump(tester, _trip(id: _id));
    await _tap(tester, 'Web link');

    final link = Uri.parse(shared.texts.single);
    expect(link.origin, 'https://api.transitous.org');
    expect(link.queryParameters['itineraryId'], _id);
  });

  testWidgets('the text is the trip written out, and nothing else', (
    tester,
  ) async {
    final shared = await _pump(tester, _trip(id: _id));
    await _tap(tester, 'Text');

    final text = shared.texts.single;
    expect(text, startsWith('S+U Berlin Hauptbahnhof → Flughafen BER\n'));
    expect(text, isNot(contains('motis://')));
    expect(text, isNot(contains('https://')));
  });

  testWidgets('logs how the trip was shared, without the trip', (tester) async {
    final original = AppLog.sink;
    addTearDown(() => AppLog.sink = original);
    final logged = <String>[];
    AppLog.sink = (record, {required toPlatform}) {
      if (record.name == 'ShareTrip') logged.add(record.message);
    };
    await _pump(tester, _trip(id: _id));
    await _tap(tester, 'Text');

    expect(logged, ['Shared as text']);
  });

  testWidgets('every share is titled with where the trip goes', (tester) async {
    final shared = await _pump(tester, _trip(id: _id));
    await _tap(tester, 'Text');
    expect(shared.subjects.single, 'S+U Berlin Hauptbahnhof → Flughafen BER');
  });

  testWidgets('a trip without an id offers only the text', (tester) async {
    final shared = await _pump(tester, _trip());
    expect(find.text('Not available for this trip'), findsNWidgets(2));

    await _tap(tester, 'App link');
    await _tap(tester, 'Web link');
    expect(shared.texts, isEmpty);

    await _tap(tester, 'Text');
    expect(shared.texts, hasLength(1));
  });

  testWidgets('a trip without an id links by the id it was given', (
    tester,
  ) async {
    final shared = await _pump(tester, _trip(), linkId: Future.value('joined'));
    await _tap(tester, 'App link');

    expect(
      Uri.parse(shared.texts.single).queryParameters['itineraryId'],
      'joined',
    );
  });

  testWidgets('add to calendar hands over the whole trip, linked', (
    tester,
  ) async {
    final itinerary = _trip(id: _id);
    final shared = await _pump(tester, itinerary);
    await _tap(tester, 'Add to calendar');

    final event = shared.events.single;
    expect(event.title, 'S+U Berlin Hauptbahnhof → Flughafen BER');
    expect(event.start, itinerary.startTime);
    expect(event.end, itinerary.endTime);
    // The share page, which opens the trip in the app with live times.
    expect(event.description, contains('https://blauertee.github.io/fw/'));
    expect(shared.texts, isEmpty);
    expect(find.byType(ShareTripSheet), findsNothing, reason: 'closed');
    expect(shared.noCalendarApp, 0);
  });

  testWidgets('a trip without an id still goes into the calendar', (
    tester,
  ) async {
    final shared = await _pump(tester, _trip());
    await _tap(tester, 'Add to calendar');

    expect(shared.events.single.description, isNot(contains('https://')));
  });

  testWidgets('no calendar app to take it says so', (tester) async {
    final shared = await _pump(tester, _trip(id: _id), calendarTakes: false);
    await _tap(tester, 'Add to calendar');

    expect(shared.events, hasLength(1));
    expect(shared.noCalendarApp, 1);
  });

  testWidgets('without a calendar to add to, the row is left out', (
    tester,
  ) async {
    await _pump(tester, _trip(id: _id), withCalendar: false);
    expect(find.text('Add to calendar'), findsNothing);
    expect(find.text('Text'), findsOneWidget);
  });

  testWidgets('opens before the link is found, then fills it in', (
    tester,
  ) async {
    final linkId = Completer<String?>();
    final shared = await _pump(tester, _trip(), linkId: linkId.future);

    expect(find.byType(ShareTripSheet), findsOneWidget, reason: 'open');
    expect(
      find.text('Opens in Transportia+ or another MOTIS app'),
      findsNothing,
    );
    expect(find.text('Not available for this trip'), findsNothing);
    await _tap(tester, 'App link');
    await _tap(tester, 'Add to calendar');
    expect(shared.texts, isEmpty, reason: 'no link to send yet');
    expect(shared.events, isEmpty, reason: 'the event carries the link');

    linkId.complete('joined');
    await tester.pump();
    await _tap(tester, 'App link');
    expect(
      Uri.parse(shared.texts.single).queryParameters['itineraryId'],
      'joined',
    );
  });

  testWidgets('the text can be sent while the link is found', (tester) async {
    final shared = await _pump(
      tester,
      _trip(),
      linkId: Completer<String?>().future,
    );
    await _tap(tester, 'Text');
    expect(shared.texts.single, startsWith('S+U Berlin Hauptbahnhof'));
  });

  testWidgets('no link found offers only the text and the calendar', (
    tester,
  ) async {
    final linkId = Completer<String?>();
    final shared = await _pump(tester, _trip(), linkId: linkId.future);
    linkId.complete(null);
    await tester.pump();

    expect(find.text('Not available for this trip'), findsNWidgets(2));
    await _tap(tester, 'Add to calendar');
    expect(shared.events.single.description, isNot(contains('https://')));
  });

  testWidgets('a link that fails to come is no link', (tester) async {
    final linkId = Completer<String?>();
    await _pump(tester, _trip(), linkId: linkId.future);
    linkId.completeError(StateError('offline'));
    await tester.pump();

    expect(find.text('Not available for this trip'), findsNWidgets(2));
  });

  testWidgets('a link found after the sheet closed is let go', (tester) async {
    final linkId = Completer<String?>();
    await _pump(tester, _trip(), linkId: linkId.future);
    await _tap(tester, 'Text');
    expect(find.byType(ShareTripSheet), findsNothing, reason: 'closed');

    linkId.complete('joined');
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
