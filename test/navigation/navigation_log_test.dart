import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/navigation/back_step.dart';
import 'package:transportia/navigation/navigation_log.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/utils/app_log.dart';

class _DetailScreen extends StatelessWidget {
  const _DetailScreen();

  @override
  Widget build(BuildContext context) => const Text('Detail');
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

    navigator.openScreen<void>(const _DetailScreen());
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

    navigator.openSheet<void>(
      label: 'Stop departures',
      builder: (_) => const Text('sheet'),
    );
    await tester.pumpAndSettle();
    navigator.openDialog<void>(
      label: 'Edit favourite',
      builder: (_) => const Text('dialog'),
    );
    await tester.pumpAndSettle();

    expect(messages(), [
      'open sheet "Stop departures" over home',
      'open dialog "Edit favourite" over sheet "Stop departures"',
    ]);
  });

  testWidgets('logs a replaced screen', (tester) async {
    final navigator = await pumpHome(tester);
    navigator.openScreen<void>(const Text('Loading'));
    await tester.pumpAndSettle();
    logged.clear();

    navigator.replaceScreen<void>(const _DetailScreen());
    await tester.pumpAndSettle();

    expect(messages(), ['replace Text with _DetailScreen']);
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
