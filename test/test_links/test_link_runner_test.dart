import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/navigation/open_routes.dart';
import 'package:transportia/navigation/tabs.dart';
import 'package:transportia/screens/advanced_settings_screen.dart';
import 'package:transportia/screens/app_logs_screen.dart';
import 'package:transportia/test_links/test_link.dart';
import 'package:transportia/test_links/test_link_runner.dart';
import 'package:transportia/test_links/test_status.dart';

import '../support/app_shell.dart';

/// Answers a place search with Alexanderplatz, and nothing else.
void _serveAlexanderplatz() {
  final original = TransitousClient.instance;
  addTearDown(() => TransitousClient.instance = original);
  final found = File(
    'test/fixtures/transitous/geocode.json',
  ).readAsStringSync();
  TransitousClient.instance = TransitousClient(
    httpClient: MockClient(
      (request) async => request.url.path.endsWith('/geocode')
          ? http.Response(
              found,
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            )
          : http.Response('{}', 404),
    ),
  );
}

void main() {
  late Directory folder;
  late OpenRoutes routes;
  late TestStatus status;
  late List<TabRequest> asked;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('test_links');
    routes = OpenRoutes();
    status = TestStatus(folder, routes: routes);
    asked = [];
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Future<void> pumpTabs(WidgetTester tester) => pumpInAppShell(
    tester,
    TabHost(onRequest: asked.add, child: const Text('Tabs')),
  );

  /// Follows the link and gives what the status then says of it.
  Future<Map<String, Object?>> follow(
    WidgetTester tester,
    String link, {
    bool hasTabs = true,
  }) async {
    TestLinkRunner.run(
      tester.element(find.text('Tabs', skipOffstage: false)),
      Uri.parse('$kTestLinkScheme://$link'),
      hasTabs: hasTabs,
      status: status,
    );
    await tester.pumpAndSettle();
    return status.snapshot()['link']! as Map<String, Object?>;
  }

  testWidgets('opens a screen over the ones it is reached through', (
    tester,
  ) async {
    await pumpTabs(tester);
    final link = await follow(tester, 'open/settings/advanced/logs?token=7');
    expect(link, {'token': '7', 'state': 'done'});
    expect((asked.single as ShowTab).tab, AppTab.settings);
    expect(find.byType(AppLogsScreen), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AppLogsScreen), findsNothing);
    expect(find.byType(AdvancedSettingsScreen), findsOneWidget);
  });

  testWidgets('closes what was open before', (tester) async {
    await pumpTabs(tester);
    await follow(tester, 'open/settings/legal');
    await follow(tester, 'open/trips');
    expect((asked.last as ShowTab).tab, AppTab.trips);
    expect(find.text('Tabs'), findsOneWidget);
  });

  testWidgets('says what screens and trips there are when asked for others', (
    tester,
  ) async {
    await pumpTabs(tester);
    var link = await follow(tester, 'open/nowhere');
    expect(link['state'], 'failed');
    expect(link['error'], contains('settings/appearance'));

    link = await follow(tester, 'open/trips/1');
    expect(link['error'], contains('there are 0'));
    expect(asked, isEmpty);
  });

  testWidgets('opens nothing over the welcome flow', (tester) async {
    await pumpTabs(tester);
    final link = await follow(tester, 'open/trips', hasTabs: false);
    expect(link['error'], contains('welcome_seen'));
    expect(asked, isEmpty);
    expect((await follow(tester, 'status', hasTabs: false))['state'], 'done');
  });

  testWidgets('the search form gets the ends it was given', (tester) async {
    _serveAlexanderplatz();
    await pumpTabs(tester);
    final link = await follow(
      tester,
      'search?view=form&from=52.5251,13.3694&to=Alexanderplatz'
      '&time=2026-05-04T09:30',
    );
    expect(link['state'], 'done');
    final params = (asked.single as PlanJourney).params;
    expect(params.from!.lat, 52.5251);
    expect(params.to!.name, contains('Alexanderplatz'));
    expect(params.time.dateTime, DateTime(2026, 5, 4, 9, 30));
    expect(params.time.isNow, isFalse);
  });

  testWidgets('storage is changed from a file and dumped to one', (
    tester,
  ) async {
    await pumpTabs(tester);
    File(
      '${folder.path}/a.json',
    ).writeAsStringSync('{"set": {"show_calories": true}}');
    var link = await follow(tester, 'storage/patch?file=a.json&restart=0');
    expect(link['state'], 'done');
    expect(await SharedPreferencesAsync().getBool('show_calories'), isTrue);

    link = await follow(tester, 'storage/dump?file=b.json');
    expect(link['state'], 'done');
    expect(
      File('${folder.path}/b.json').readAsStringSync(),
      contains('"show_calories": true'),
    );
  });

  testWidgets('a storage file in parts is read as one', (tester) async {
    await pumpTabs(tester);
    final bytes = gzip.encode('{"set": {"show_calories": true}}'.codeUnits);
    File('${folder.path}/a.1').writeAsBytesSync(bytes.sublist(0, 9));
    File('${folder.path}/a.2').writeAsBytesSync(bytes.sublist(9));

    var link = await follow(tester, 'storage/patch?file=a&parts=3&restart=0');
    expect(link['error'], contains('a.3'));
    link = await follow(tester, 'storage/patch?file=a&parts=2&restart=0');
    expect(link['state'], 'done');
    expect(await SharedPreferencesAsync().getBool('show_calories'), isTrue);
  });

  testWidgets('a storage file that is no good changes nothing', (tester) async {
    await pumpTabs(tester);
    var link = await follow(tester, 'storage/replace?file=none.json&restart=0');
    expect(link['error'], contains('none.json'));

    File(
      '${folder.path}/a.json',
    ).writeAsStringSync('{"set": {"good": 1, "bad": null}}');
    link = await follow(tester, 'storage/patch?file=a.json&restart=0');
    expect(link['error'], contains('"bad"'));
    expect(await SharedPreferencesAsync().getInt('good'), isNull);
  });
}
