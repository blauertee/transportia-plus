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
import 'package:transportia/widgets/stop_departures_sheet.dart';

final DateTime _now = DateTime(2026, 12, 26, 17, 5);

void main() {
  late List<Uri> asked;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    asked = [];
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient((request) async {
        asked.add(request.url);
        return http.Response(
          jsonEncode({'stopTimes': <Object>[]}),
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
}
