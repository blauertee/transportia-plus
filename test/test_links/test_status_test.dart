import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shimmer/shimmer.dart';
import 'package:transportia/navigation/open_routes.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/test_links/test_status.dart';

class _Page extends StatelessWidget with Screen<Never> {
  const _Page(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

const _loading = Shimmer(
  gradient: LinearGradient(colors: [Color(0xFF000000), Color(0xFFFFFFFF)]),
  child: SizedBox(width: 10, height: 10),
);

void main() {
  late Directory folder;
  late OpenRoutes routes;
  late TestStatus status;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('test_status');
    routes = OpenRoutes();
    status = TestStatus(folder, routes: routes);
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Future<void> pump(WidgetTester tester, Widget home) =>
      tester.pumpWidget(CupertinoApp(navigatorObservers: [routes], home: home));

  BuildContext contextOf(WidgetTester tester, String text) =>
      tester.element(find.text(text));

  List<Map<String, Object?>> nodes() =>
      (status.snapshot()['nodes']! as List).cast<Map<String, Object?>>();

  testWidgets('gives each label its place in physical pixels', (tester) async {
    final semantics = tester.ensureSemantics();
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(800, 1600);
    addTearDown(tester.view.reset);
    await pump(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: 30, top: 50),
          child: Semantics(
            label: 'Save',
            selected: true,
            onTap: () {},
            child: const SizedBox(width: 100, height: 40),
          ),
        ),
      ),
    );

    final save = nodes().singleWhere((node) => node['label'] == 'Save');
    expect(save['rect'], [60, 100, 260, 180]);
    expect(save['can'], ['tap']);
    expect(save['selected'], isTrue);
    expect(save, isNot(contains('checked')));
    semantics.dispose();
  });

  testWidgets('says which labels are scrolled out of view', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(
      tester,
      SingleChildScrollView(
        child: Column(
          children: const [
            SizedBox(height: 100, child: Text('Near')),
            SizedBox(height: 650),
            SizedBox(height: 100, child: Text('Far')),
          ],
        ),
      ),
    );

    Map<String, Object?> labelled(String label) =>
        nodes().singleWhere((node) => node['label'] == label);
    expect(labelled('Near'), isNot(contains('offscreen')));
    expect(labelled('Far')['offscreen'], isTrue);
    semantics.dispose();
  });

  testWidgets('says which labels the keyboard covers', (tester) async {
    final semantics = tester.ensureSemantics();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.reset);
    await pump(
      tester,
      const Column(
        children: [
          SizedBox(height: 500, child: Text('Above')),
          SizedBox(height: 300, child: Text('Below')),
        ],
      ),
    );
    List<Object?> covered() => [
      for (final node in nodes())
        if (node['covered'] == true) node['label'],
    ];
    expect(covered(), isEmpty);

    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    expect(covered(), ['Below']);
    semantics.dispose();
  });

  testWidgets('names what is open, and says when it is moving', (tester) async {
    await pump(tester, const Text('Tabs'));
    contextOf(tester, 'Tabs').open(const _Page(Text('Next')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    var now = status.snapshot();
    expect(now['open'], ['home', '_Page']);
    expect(now['screen'], '_Page');
    expect(now['moving'], isTrue);

    await tester.pumpAndSettle();
    expect(status.snapshot()['moving'], isFalse);

    contextOf(tester, 'Next').goBack();
    await tester.pumpAndSettle();
    now = status.snapshot();
    expect(now['open'], ['home']);
    expect(now['moving'], isFalse);
  });

  testWidgets('a screen put in another\'s place takes it', (tester) async {
    await pump(tester, const Text('Tabs'));
    const first = _Page(Text('First'));
    contextOf(tester, 'Tabs').open(first);
    await tester.pumpAndSettle();
    first.replaceWith(
      contextOf(tester, 'First'),
      const _Page(Text('Second')),
      atOnce: true,
    );
    await tester.pumpAndSettle();
    expect(status.snapshot()['open'], ['home', '_Page']);
  });

  testWidgets('only what is on the screen counts as loading', (tester) async {
    await pump(
      tester,
      const IndexedStack(index: 1, children: [_loading, Text('Tabs')]),
    );
    expect(status.snapshot()['loading'], isFalse);

    contextOf(tester, 'Tabs').open(const _Page(_loading));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(status.snapshot()['loading'], isTrue);
  });

  testWidgets('settles once it was idle and the same for a while', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    bool settled() => status.snapshot()['settled']! as bool;

    await pump(tester, const Text('One'));
    expect([settled(), settled(), settled()], [false, false, true]);

    await pump(tester, const Text('Two'));
    expect([settled(), settled(), settled()], [false, false, true]);

    await pump(tester, _loading);
    expect([settled(), settled(), settled()], [false, false, false]);
    // Its shimmer would go on for ever.
    await pump(tester, const Text('Two'));
    semantics.dispose();
  });

  testWidgets('a link under way keeps it from settling', (tester) async {
    await pump(tester, const Text('One'));
    status.linkIs(TestLinkState.running, token: 'a');
    for (var i = 0; i < 4; i++) {
      expect(status.snapshot()['settled'], isFalse);
    }
    status.linkIs(TestLinkState.failed, token: 'a', error: 'no');
    expect(status.snapshot()['link'], {
      'token': 'a',
      'state': 'failed',
      'error': 'no',
    });
  });

  testWidgets('a link that restarted the app is done in the next one', (
    tester,
  ) async {
    await pump(tester, const Text('One'));
    status.linkIs(TestLinkState.restarting, token: 'a');
    final written =
        jsonDecode(File('${folder.path}/status.json').readAsStringSync())
            as Map<String, dynamic>;
    expect((written['link'] as Map)['state'], 'restarting');

    final next = TestStatus(folder, routes: routes)..readLastLink();
    expect(next.snapshot()['link'], {'token': 'a', 'state': 'done'});
  });

  testWidgets('starts with no status, or one it cannot read', (tester) async {
    await pump(tester, const Text('One'));
    status.readLastLink();
    expect(status.snapshot()['link'], isNull);

    File('${folder.path}/status.json').writeAsStringSync('{"li');
    status.readLastLink();
    expect(status.snapshot()['link'], isNull);
  });
}
