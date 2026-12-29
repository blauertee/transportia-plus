import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/itinerary_detail_screen.dart';
import 'package:transportia/screens/itinerary_map_screen.dart';
import 'package:transportia/widgets/journey/change_sheet.dart';

import '../support/line_fixtures.dart';
import '../support/trip_plans_fixture.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _open(WidgetTester tester, Itinerary itinerary) async {
  tester.view.physicalSize = const Size(400, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // The map asks for a native view; leave it pending so the rest draws.
  const channel = SystemChannels.platform_views;
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    channel,
    (call) => call.method == 'create'
        ? Completer<Object?>().future
        : Future<Object?>.value(),
  );
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  await tester.pumpWidget(
    ChangeNotifierProvider<ThemeProvider>(
      create: (_) => ThemeProvider(),
      child: CupertinoApp(
        home: ItineraryDetailScreen(
          itinerary: itinerary,
          now: itinerary.startTime.subtract(const Duration(days: 1)),
        ),
      ),
    ),
  );
  await _settle(tester);
}

/// The words under a place that start with [says], whichever spaces they have.
Finder _words(String says) =>
    find.textContaining(RegExp('^${says.replaceAll(' ', r'\s')}'));

/// The leg the map is open on; null where it isn't.
int? _legOnMap(WidgetTester tester) => tester
    .widgetList<ItineraryMapScreen>(find.byType(ItineraryMapScreen))
    .firstOrNull
    ?.initialLegIndex;

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  for (final (name, says, leg) in [
    ('the walk to the first stop', '4m walk', 0),
    ('the walk from the last one', '5m walk', 6),
  ]) {
    testWidgets('$name opens on the map at once', (tester) async {
      await _open(tester, tripPlanA());
      await tester.tap(_words(says));
      await _settle(tester);
      expect(find.byType(ChangeSheet), findsNothing);
      expect(_legOnMap(tester), leg);
    });
  }

  testWidgets('a change still says first what can be done there', (
    tester,
  ) async {
    await _open(tester, tripPlanA());
    await tester.tap(_words('3m to change'));
    await _settle(tester);
    expect(find.byType(ChangeSheet), findsOneWidget);
    expect(find.byType(ItineraryMapScreen), findsNothing);
  });

  testWidgets('what an operator says about a walk is still there in full', (
    tester,
  ) async {
    const title = 'Lift out of order';
    const detail = 'Use the ramp on the north side.';
    await _open(
      tester,
      capturedItinerary(
        'plan_trip_plans',
        edit: (legs) => (legs.last['to'] as Map)['alerts'] = [
          {'headerText': title, 'descriptionText': detail},
        ],
      ),
    );
    await tester.tap(find.bySemanticsLabel(title));
    await _settle(tester);
    expect(find.byType(ChangeSheet), findsOneWidget);
    expect(find.textContaining(detail), findsOneWidget);

    await tester.tapAt(const Offset(200, 20));
    await _settle(tester);
    await tester.tap(_words('5m walk'));
    await _settle(tester);
    expect(find.byType(ChangeSheet), findsNothing);
    expect(_legOnMap(tester), 6);
  });
}
