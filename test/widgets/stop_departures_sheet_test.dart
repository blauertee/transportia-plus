import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/widgets/date_label.dart';
import 'package:transportia/widgets/stop_departures_sheet.dart';

final DateTime _now = DateTime(2026, 12, 26, 17, 5);

void main() {
  late List<Uri> asked;

  /// When the trains the server answers with leave.
  late List<DateTime> leaving;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    asked = [];
    leaving = const [];
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient((request) async {
        asked.add(request.url);
        return http.Response(
          jsonEncode({
            'stopTimes': [
              for (final time in leaving)
                {
                  'place': {
                    'name': 'Alexanderplatz',
                    'lat': 52.52,
                    'lon': 13.41,
                    'departure': time.toUtc().toIso8601String(),
                  },
                  'mode': 'SUBWAY',
                  'headsign': 'S+U Pankow (Berlin)',
                  'displayName': 'U2',
                  'tripId': 'trip-$time',
                },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
  });

  tearDown(() => TransitousClient.instance = TransitousClient());

  Future<void> pump(WidgetTester tester, DateTime referenceTime) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<ThemeProvider>(
        create: (_) => ThemeProvider(),
        child: CupertinoApp(
          home: StopDeparturesSheet(
            stopId: 'de-DELFI_de:11000:900100003',
            stopName: 'Alexanderplatz',
            referenceTime: referenceTime,
            clock: () => _now,
            tz: null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final (whenItIs, time, heading, isAsked) in [
    (
      'still ahead today',
      DateTime(2026, 12, 26, 17, 20),
      'DEPARTURES FROM 17:20',
      true,
    ),
    (
      'ahead on another day',
      DateTime(2026, 12, 27, 9, 27),
      'DEPARTURES FROM SUN 27 DEC 09:27',
      true,
    ),
    (
      'passed already',
      DateTime(2026, 12, 26, 16, 58),
      'DEPARTURES FROM NOW',
      false,
    ),
    ('of a past trip', DateTime(2026, 3, 2, 8), 'DEPARTURES FROM NOW', false),
    ('that is now', _now, 'DEPARTURES FROM NOW', false),
  ]) {
    testWidgets('a stop\'s time $whenItIs', (tester) async {
      await pump(tester, time.toUtc());

      expect(find.text(heading), findsOne);
      final from = asked.single.queryParameters['time'];
      expect(
        from == null ? null : DateTime.parse(from).toLocal(),
        isAsked ? time : null,
      );
    });
  }

  group('the day', () {
    final tomorrow = DateTime(2026, 12, 27, 9, 27);

    /// The days named over the departures, from the top.
    List<String> days(WidgetTester tester) => [
      for (final text in tester.widgetList<Text>(
        find.descendant(
          of: find.byType(DateLabel),
          matching: find.byType(Text),
        ),
      ))
        text.data!,
    ];

    testWidgets('is not said again under a heading that names it', (
      tester,
    ) async {
      leaving = [tomorrow, tomorrow.add(const Duration(minutes: 3))];
      await pump(tester, tomorrow);

      expect(find.text('DEPARTURES FROM SUN 27 DEC 09:27'), findsOne);
      expect(find.text('09:27'), findsOne);
      expect(days(tester), isEmpty);
    });

    testWidgets('is not said under a heading for today', (tester) async {
      leaving = [DateTime(2026, 12, 26, 17, 21)];
      await pump(tester, DateTime(2026, 12, 26, 17, 20));
      expect(find.text('17:21'), findsOne);
      expect(days(tester), isEmpty);
    });

    testWidgets('is not said under a heading for now', (tester) async {
      leaving = [_now];
      await pump(tester, DateTime(2026, 12, 26, 9));
      expect(find.text('17:05'), findsOne);
      expect(days(tester), isEmpty);
    });

    testWidgets('is said where the first departure is on a later one', (
      tester,
    ) async {
      leaving = [DateTime(2026, 12, 28, 4, 31)];
      await pump(tester, tomorrow);
      expect(days(tester), ['Mon 28 Dec']);
    });

    testWidgets('is said where now has nothing left today', (tester) async {
      leaving = [DateTime(2026, 12, 27, 4, 31)];
      await pump(tester, _now);
      expect(days(tester), ['Sun 27 Dec']);
    });

    testWidgets('is said where it changes further down', (tester) async {
      leaving = [
        DateTime(2026, 12, 27, 23, 58),
        DateTime(2026, 12, 28),
        DateTime(2026, 12, 28, 0, 4),
      ];
      await pump(tester, DateTime(2026, 12, 27, 23, 50));
      expect(days(tester), ['Mon 28 Dec']);
      expect(
        tester.getTopLeft(find.byType(DateLabel)).dy,
        greaterThan(tester.getTopLeft(find.text('23:58')).dy),
      );
    });
  });
}
