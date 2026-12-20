import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/results_view.dart';
import 'package:transportia/models/routing_params.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/itinerary_list_screen.dart';
import 'package:transportia/services/transitous_geocode_service.dart';

/// Literal, as a released build will have written it.
const String _defaultResultsView = 'default_results_view';

final _params = RoutingParams(
  from: TransitousLocationSuggestion(
    id: 'from',
    name: 'Hauptbahnhof',
    lat: 52.525,
    lon: 13.369,
    type: 'STOP',
  ),
  to: TransitousLocationSuggestion(
    id: 'to',
    name: 'Alexanderplatz',
    lat: 52.521,
    lon: 13.413,
    type: 'STOP',
  ),
  time: TimeSelection(
    dateTime: DateTime(2026, 10, 2, 9, 30),
    isArriveBy: false,
  ),
);

void _store(String view) {
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.withData({_defaultResultsView: view});
}

Future<ThemeProvider> _loaded() async {
  final provider = ThemeProvider();
  while (!provider.isInitialized) {
    await Future<void>.delayed(Duration.zero);
  }
  return provider;
}

Future<void> _pumpResults(
  WidgetTester tester, {
  String? stored,
  ResultsView? initialView,
}) async {
  if (stored != null) _store(stored);
  final theme = (await tester.runAsync(_loaded))!;
  await tester.pumpWidget(
    ChangeNotifierProvider<ThemeProvider>.value(
      value: theme,
      child: CupertinoApp(
        home: ItineraryListScreen(params: _params, initialView: initialView),
      ),
    ),
  );
  await tester.pump();
}

ResultsView _selected(WidgetTester tester) =>
    tester.widget<ResultsViewTabs>(find.byType(ResultsViewTabs)).selected;

/// The tab labels from left to right.
List<String> _tabOrder(WidgetTester tester) {
  Finder tab(String label) => find.descendant(
    of: find.byType(ResultsViewTabs),
    matching: find.text(label),
  );
  final list = tester.getCenter(tab('List')).dx;
  final mesh = tester.getCenter(tab('Mesh')).dx;
  return list < mesh ? ['List', 'Mesh'] : ['Mesh', 'List'];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient((_) async => http.Response('{}', 500)),
    );
  });

  tearDown(() {
    TransitousClient.instance = TransitousClient();
  });

  group('the setting', () {
    test('is the list when nothing is stored', () async {
      final provider = await _loaded();

      expect(provider.defaultResultsView, ResultsView.list);
    });

    test('a stored Mesh is honoured', () async {
      _store('graph');

      final provider = await _loaded();

      expect(provider.defaultResultsView, ResultsView.graph);
    });

    test('a value it does not know falls back to the list', () async {
      _store('table');

      final provider = await _loaded();

      expect(provider.defaultResultsView, ResultsView.list);
    });

    test('picking the Mesh is stored and announced once', () async {
      final provider = await _loaded();
      var notified = 0;
      provider.addListener(() => notified++);

      await provider.setDefaultResultsView(ResultsView.graph);
      await provider.setDefaultResultsView(ResultsView.graph);

      expect(provider.defaultResultsView, ResultsView.graph);
      expect(notified, 1);
      expect(
        await SharedPreferencesAsync().getString(_defaultResultsView),
        'graph',
      );
    });
  });

  testWidgets('results open on the list, its tab first, by default', (
    tester,
  ) async {
    await _pumpResults(tester);

    expect(_selected(tester), ResultsView.list);
    expect(_tabOrder(tester), ['List', 'Mesh']);
  });

  testWidgets('with the Mesh as default, results open on it, its tab first', (
    tester,
  ) async {
    await _pumpResults(tester, stored: 'graph');

    expect(_selected(tester), ResultsView.graph);
    expect(_tabOrder(tester), ['Mesh', 'List']);
  });

  testWidgets('a view asked for wins over the default', (tester) async {
    await _pumpResults(tester, stored: 'graph', initialView: ResultsView.list);

    expect(_selected(tester), ResultsView.list);
    expect(_tabOrder(tester), ['Mesh', 'List']);
  });
}
