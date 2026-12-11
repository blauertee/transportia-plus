import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/navigation/routes.dart';

class _Extend extends Task<String> {}

class _Backup extends Task<String> {}

/// Shows its name and the task it is part of.
class _Page extends StatelessWidget with Screen<String> {
  const _Page(this.name);

  final String name;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFFFFFFFF),
    child: Center(
      child: Text('$name: ${context.task<Task<String>>().runtimeType}'),
    ),
  );
}

class _AskDialog extends StatelessWidget with Dialog<String> {
  const _AskDialog();

  @override
  String get routeLabel => 'Ask';

  @override
  Widget build(BuildContext context) =>
      Center(child: Text('Ask: ${context.task<Task<String>>().runtimeType}'));
}

Finder _page(String name) => find.textContaining('$name: ');

BuildContext _in(WidgetTester tester, String name) =>
    tester.element(_page(name));

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

/// The itinerary, over the tabs.
Future<void> _pumpItinerary(WidgetTester tester) async {
  await tester.pumpWidget(const CupertinoApp(home: _Page('Tabs')));
  _in(tester, 'Tabs').open(const _Page('Itinerary'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('every screen and dialog opened during a task is part of it', (
    tester,
  ) async {
    await _pumpItinerary(tester);
    final task = _Extend();
    _in(tester, 'Itinerary').start(
      task,
      const _Page('Search').followedBy((_) => const _Page('Results')),
    );
    await tester.pumpAndSettle();
    expect(_in(tester, 'Search').task<_Extend>(), same(task));

    tester
        .widget<_Page>(find.byType(_Page).last)
        .answer(_in(tester, 'Search'), 'Hauptbahnhof');
    await tester.pumpAndSettle();
    expect(_in(tester, 'Results').task<_Extend>(), same(task));

    _in(tester, 'Results').open(const _AskDialog());
    await tester.pumpAndSettle();
    expect(_in(tester, 'Ask').task<_Extend>(), same(task));
    expect(_in(tester, 'Ask').task<_Backup>(), isNull);
  });

  testWidgets('finishing goes back to where it was started, with the result', (
    tester,
  ) async {
    await _pumpItinerary(tester);
    final task = _Extend();
    final longer = _in(tester, 'Itinerary').start(task, const _Page('Search'));
    await tester.pumpAndSettle();
    _in(tester, 'Search').open(const _Page('Results'));
    await tester.pumpAndSettle();
    _in(tester, 'Results').open(const _Page('Detail'));
    await tester.pumpAndSettle();

    task.finish(_in(tester, 'Detail'), 'the longer trip');
    await tester.pumpAndSettle();

    expect(await longer, 'the longer trip');
    expect(_page('Itinerary'), findsOneWidget);
    expect(find.byType(_Page, skipOffstage: false), findsNWidgets(2));
  });

  testWidgets('going back past the first screen drops the task', (
    tester,
  ) async {
    await _pumpItinerary(tester);
    final longer = _in(
      tester,
      'Itinerary',
    ).start(_Extend(), const _Page('Search'));
    await tester.pumpAndSettle();

    await _back(tester);

    expect(await longer, isNull);
    _in(tester, 'Itinerary').open(const _Page('Another search'));
    await tester.pumpAndSettle();
    expect(find.text('Another search: Null'), findsOneWidget);
  });

  testWidgets('a task within a task goes back to the outer one', (
    tester,
  ) async {
    await _pumpItinerary(tester);
    final outer = _Extend();
    _in(tester, 'Itinerary').start(outer, const _Page('Results'));
    await tester.pumpAndSettle();
    final inner = _Backup();
    final backup = _in(tester, 'Results').start(inner, const _Page('Mesh'));
    await tester.pumpAndSettle();
    expect(find.text('Mesh: _Backup'), findsOneWidget);

    inner.finish(_in(tester, 'Mesh'), 'Plan B');
    await tester.pumpAndSettle();

    expect(await backup, 'Plan B');
    expect(find.text('Results: _Extend'), findsOneWidget);
  });

  testWidgets('a screen put in the place of another stays in its task', (
    tester,
  ) async {
    await _pumpItinerary(tester);
    _in(tester, 'Itinerary').start(_Extend(), const _Page('Plan A'));
    await tester.pumpAndSettle();

    tester
        .widget<_Page>(find.byType(_Page).last)
        .replaceWith(_in(tester, 'Plan A'), const _Page('Plan B'));
    await tester.pumpAndSettle();

    expect(find.text('Plan B: _Extend'), findsOneWidget);
  });

  testWidgets('a task finished twice keeps its first result', (tester) async {
    await _pumpItinerary(tester);
    final task = _Extend();
    final longer = _in(tester, 'Itinerary').start(task, const _Page('Search'));
    await tester.pumpAndSettle();
    final context = _in(tester, 'Search');

    task.finish(context, 'first');
    task.finish(context, 'second');
    await tester.pumpAndSettle();

    expect(await longer, 'first');
    expect(_page('Itinerary'), findsOneWidget);
  });
}
