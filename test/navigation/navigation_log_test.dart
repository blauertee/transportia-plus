import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/navigation/back_step.dart';
import 'package:transportia/navigation/navigation_log.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/utils/app_log.dart';

class _DetailScreen extends StatelessWidget with Screen<Never> {
  const _DetailScreen();

  @override
  Widget build(BuildContext context) => const Text('Detail');
}

class _LoadingScreen extends StatelessWidget with Screen<Never> {
  const _LoadingScreen();

  @override
  Widget build(BuildContext context) => const Text('Loading');
}

class _DeparturesSheet extends StatelessWidget with Sheet<Never> {
  const _DeparturesSheet();

  @override
  String get routeLabel => 'Stop departures';

  @override
  Widget build(BuildContext context) => const Text('sheet');
}

class _EditDialog extends StatelessWidget with Dialog<Never> {
  const _EditDialog();

  @override
  String get routeLabel => 'Edit favourite';

  @override
  Widget build(BuildContext context) => const Text('dialog');
}

void main() {
  final original = AppLog.sink;
  late List<LogRecord> logged;
  setUp(() {
    logged = [];
    AppLog.sink = (record, {required toPlatform}) {
      if (record.name == 'Navigation') logged.add(record);
    };
  });
  tearDown(() => AppLog.sink = original);

  List<String> messages() => logged.map((r) => r.message).toList();

  Future<NavigatorState> pumpHome(WidgetTester tester, {Widget? home}) async {
    await tester.pumpWidget(
      CupertinoApp(
        navigatorObservers: [NavigationLog()],
        home: home ?? const Text('Home'),
      ),
    );
    return tester.state<NavigatorState>(find.byType(Navigator));
  }

  testWidgets('names a screen by its type, opened and closed', (tester) async {
    final navigator = await pumpHome(tester);
    logged.clear();

    navigator.open(const _DetailScreen());
    await tester.pumpAndSettle();
    navigator.pop();
    await tester.pumpAndSettle();

    expect(messages(), [
      'open _DetailScreen over home',
      'close _DetailScreen, back to home',
    ]);
    expect(logged.map((r) => r.level), everyElement(LogLevel.info));
  });

  testWidgets('names a sheet and a dialog by their label', (tester) async {
    final navigator = await pumpHome(tester);
    logged.clear();

    navigator.open(const _DeparturesSheet());
    await tester.pumpAndSettle();
    navigator.open(const _EditDialog());
    await tester.pumpAndSettle();

    expect(messages(), [
      'open sheet "Stop departures" over home',
      'open dialog "Edit favourite" over sheet "Stop departures"',
    ]);
  });

  testWidgets('logs a replaced screen', (tester) async {
    final navigator = await pumpHome(tester);
    navigator.open(const _LoadingScreen());
    await tester.pumpAndSettle();
    logged.clear();

    tester
        .widget<_LoadingScreen>(find.byType(_LoadingScreen))
        .replaceWith(
          tester.element(find.text('Loading')),
          const _DetailScreen(),
        );
    await tester.pumpAndSettle();

    expect(messages(), ['replace _LoadingScreen with _DetailScreen']);
  });

  testWidgets('a back step is logged at debug, the screen stays', (
    tester,
  ) async {
    var undone = 0;
    final navigator = await pumpHome(
      tester,
      home: StatefulBuilder(
        builder: (context, setState) => BackStep(
          canStepBack: undone == 0,
          onStepBack: () => setState(() => undone++),
          child: const Text('Home'),
        ),
      ),
    );
    logged.clear();

    await navigator.maybePop();
    await tester.pump();

    expect(undone, 1);
    expect(logged.single.level, LogLevel.debug);
    expect(logged.single.message, 'back undoes a step on home');
  });

  test('names a route without settings by its type', () {
    expect(NavigationLog.routeName(null), 'nothing');
  });
}
