import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/navigation/routes.dart';

/// Half of the slide: long enough to have started, short of the end.
const Duration _kMidSlide = Duration(milliseconds: 150);

class _Screen extends StatelessWidget with Screen<String> {
  const _Screen(this.name, {this.child});

  final String name;
  final Widget? child;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFFFFFFFF),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [Text(name), ?child],
      ),
    ),
  );
}

class _Sheet extends StatelessWidget with Sheet<String> {
  const _Sheet(this.name);

  final String name;

  @override
  String get routeLabel => 'Test sheet';

  @override
  Widget build(BuildContext context) =>
      Align(alignment: Alignment.bottomCenter, child: Text(name));
}

class _Dialog extends StatelessWidget with Dialog<String> {
  const _Dialog(this.name);

  final String name;

  @override
  String get routeLabel => 'Test dialog';

  @override
  Widget build(BuildContext context) => Center(child: Text(name));
}

Future<NavigatorState> _pumpHome(WidgetTester tester) async {
  await tester.pumpWidget(const CupertinoApp(home: _Screen('Home')));
  return tester.state<NavigatorState>(find.byType(Navigator));
}

BuildContext _contextOf(WidgetTester tester, String name) =>
    tester.element(find.text(name));

/// Has the screen showing [name] answer as itself.
Future<void> _answer(WidgetTester tester, String name, String answer) async {
  final screen = find.ancestor(
    of: find.text(name),
    matching: find.byWidgetPredicate((widget) => widget is Openable<String>),
  );
  final widget = tester.widget(screen.first);
  final context = _contextOf(tester, name);
  switch (widget) {
    case final Screen<String> screen:
      screen.answer(context, answer);
    case final Sheet<String> sheet:
      sheet.answer(context, answer);
    case final Dialog<String> dialog:
      dialog.answer(context, answer);
  }
  await tester.pumpAndSettle();
}

void _replace(
  WidgetTester tester,
  String name,
  _Screen next, {
  bool atOnce = false,
}) => tester
    .widget<_Screen>(
      find.ancestor(of: find.text(name), matching: find.byType(_Screen)),
    )
    .replaceWith(_contextOf(tester, name), next, atOnce: atOnce);

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

double _left(WidgetTester tester, String name) =>
    tester.getTopLeft(find.text(name)).dx;

void main() {
  testWidgets('a screen slides in over one that stays where it is', (
    tester,
  ) async {
    final navigator = await _pumpHome(tester);
    final homeLeft = _left(tester, 'Home');

    navigator.open(const _Screen('Next'));
    await tester.pump();
    await tester.pump(_kMidSlide);

    expect(_left(tester, 'Home'), homeLeft, reason: 'underneath, unmoved');
    expect(_left(tester, 'Next'), greaterThan(homeLeft), reason: 'on its way');

    await tester.pumpAndSettle();
    expect(_left(tester, 'Next'), homeLeft);
  });

  testWidgets('back slides the screen out the way it came', (tester) async {
    final navigator = await _pumpHome(tester);
    navigator.open(const _Screen('Next'));
    await tester.pumpAndSettle();
    final restingLeft = _left(tester, 'Next');

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(_kMidSlide);

    expect(find.text('Next'), findsOneWidget, reason: 'still sliding');
    expect(_left(tester, 'Next'), greaterThan(restingLeft));

    await tester.pumpAndSettle();
    expect(find.text('Next'), findsNothing);
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('a screen is clipped to its own bounds while it moves', (
    tester,
  ) async {
    final navigator = await _pumpHome(tester);
    navigator.open(const _Screen('Next'));
    await tester.pump();
    await tester.pump(_kMidSlide);

    // Inside the slide, so what hangs off the screen's edge moves with the
    // clip instead of being drawn over the screen underneath.
    final clipsInsideSlide = find
        .descendant(
          of: find.byType(SlideTransition),
          matching: find.byType(ClipRect),
        )
        .evaluate()
        .toSet();
    final clipsAroundScreen = find
        .ancestor(of: find.text('Next'), matching: find.byType(ClipRect))
        .evaluate()
        .toSet();
    expect(clipsInsideSlide.intersection(clipsAroundScreen), isNotEmpty);
  });

  testWidgets('leaving a screen puts its keyboard away', (tester) async {
    final navigator = await _pumpHome(tester);
    navigator.open(
      const _Screen(
        'Search',
        child: SizedBox(width: 200, child: CupertinoTextField(autofocus: true)),
      ),
    );
    await tester.pumpAndSettle();
    final field = tester.state<EditableTextState>(find.byType(EditableText));
    expect(field.widget.focusNode.hasFocus, isTrue);

    await tester.binding.handlePopRoute();
    await tester.pump();

    expect(field.widget.focusNode.hasFocus, isFalse);
  });

  testWidgets('replacing a screen leaves nothing of it to go back to', (
    tester,
  ) async {
    final navigator = await _pumpHome(tester);
    navigator.open(const _Screen('Loading'));
    await tester.pumpAndSettle();

    _replace(tester, 'Loading', const _Screen('Trip'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('Loading'), findsNothing);
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('a screen opened from a sheet goes back to the sheet', (
    tester,
  ) async {
    final navigator = await _pumpHome(tester);
    navigator.open(const _Sheet('Departures'));
    await tester.pumpAndSettle();

    _contextOf(tester, 'Departures').open(const _Screen('Connection'));
    await tester.pumpAndSettle();
    expect(find.text('Connection'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('Connection'), findsNothing);
    expect(find.text('Departures'), findsOneWidget);
  });

  testWidgets('a tap outside a sheet or a dialog closes it with no answer', (
    tester,
  ) async {
    final navigator = await _pumpHome(tester);
    for (final openable in <Openable<String>>[
      const _Sheet('Card'),
      const _Dialog('Card'),
    ]) {
      final answer = navigator.open(openable);
      await tester.pumpAndSettle();

      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      expect(find.text('Card'), findsNothing);
      expect(await answer, isNull);
    }
  });

  testWidgets('a swapped-in screen is there at once, with no slide', (
    tester,
  ) async {
    final navigator = await _pumpHome(tester);
    navigator.open(const _Screen('Plan A'));
    await tester.pumpAndSettle();
    final restingLeft = _left(tester, 'Plan A');

    _replace(tester, 'Plan A', const _Screen('Plan B'), atOnce: true);
    await tester.pump();

    expect(find.text('Plan A'), findsNothing);
    expect(_left(tester, 'Plan B'), restingLeft);
  });

  testWidgets('back from a swapped-in screen slides it out', (tester) async {
    final navigator = await _pumpHome(tester);
    navigator.open(const _Screen('Plan A'));
    await tester.pumpAndSettle();
    _replace(tester, 'Plan A', const _Screen('Plan B'), atOnce: true);
    await tester.pumpAndSettle();
    final restingLeft = _left(tester, 'Plan B');

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(_kMidSlide);

    expect(_left(tester, 'Plan B'), greaterThan(restingLeft));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
  });

  group('answers', () {
    testWidgets('whoever opened it gets the answer, and it closes', (
      tester,
    ) async {
      final navigator = await _pumpHome(tester);
      for (final openable in <Openable<String>>[
        const _Screen('Pick'),
        const _Sheet('Pick'),
        const _Dialog('Pick'),
      ]) {
        final String? answer;
        final waiting = navigator.open(openable);
        await tester.pumpAndSettle();
        await _answer(tester, 'Pick', 'Alexanderplatz');
        answer = await waiting;

        expect(answer, 'Alexanderplatz');
        expect(find.text('Pick'), findsNothing);
        expect(find.text('Home'), findsOneWidget);
      }
    });

    testWidgets('going back is no answer', (tester) async {
      final navigator = await _pumpHome(tester);
      final waiting = navigator.open(const _Screen('Pick'));
      await tester.pumpAndSettle();

      await _back(tester);

      expect(await waiting, isNull);
    });

    testWidgets('a screen passes on the answer of one it opened', (
      tester,
    ) async {
      final navigator = await _pumpHome(tester);
      final waiting = navigator.open(const _Screen('Search'));
      await tester.pumpAndSettle();
      final onMap = _contextOf(tester, 'Search').open(const _Screen('Map'));
      await tester.pumpAndSettle();

      await _answer(tester, 'Map', 'a point');
      await _answer(tester, 'Search', (await onMap)!);

      expect(await waiting, 'a point');
      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('a screen put in the place of another answers for it', (
      tester,
    ) async {
      final navigator = await _pumpHome(tester);
      String? answer = 'still waiting';
      navigator.open(const _Screen('Plan A')).then((value) => answer = value);
      await tester.pumpAndSettle();

      _replace(tester, 'Plan A', const _Screen('Plan B'), atOnce: true);
      await tester.pumpAndSettle();
      expect(answer, 'still waiting', reason: 'nobody went back');

      await _answer(tester, 'Plan B', 'done');
      expect(answer, 'done');
    });

    testWidgets('a second answer while it closes changes nothing', (
      tester,
    ) async {
      final navigator = await _pumpHome(tester);
      final waiting = navigator.open(const _Screen('Pick'));
      await tester.pumpAndSettle();
      final screen = tester.widget<_Screen>(find.byType(_Screen).last);
      final context = _contextOf(tester, 'Pick');

      screen.answer(context, 'first');
      screen.answer(context, 'second');
      await tester.pumpAndSettle();

      expect(await waiting, 'first');
      expect(find.text('Home'), findsOneWidget);
    });
  });

  group('one after the other', () {
    /// What the first was answered with, each time it was.
    late List<String> kept;

    Openable<String> chain({bool goesOn = true}) =>
        const _Screen('Origin', child: _Field()).followedBy((origin) {
          kept.add(origin);
          return goesOn ? const _Screen('Destination') : null;
        });

    setUp(() => kept = []);

    testWidgets('the second opens on the first, never uncovering the caller', (
      tester,
    ) async {
      final navigator = await _pumpHome(tester);
      navigator.open(chain());
      await tester.pumpAndSettle();

      tester
          .widget<_Screen>(find.byType(_Screen).last)
          .answer(_contextOf(tester, 'Origin'), 'Alexanderplatz');
      final homeLeft = _left(tester, 'Origin');
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        // Covered all the way through, by the first staying put.
        expect(
          tester.getTopLeft(find.text('Origin', skipOffstage: false)).dx,
          homeLeft,
        );
        expect(find.text('Home'), findsNothing);
      }
      expect(find.text('Destination'), findsOneWidget);
    });

    testWidgets('the last answer closes them all and is the answer', (
      tester,
    ) async {
      final navigator = await _pumpHome(tester);
      final waiting = navigator.open(chain());
      await tester.pumpAndSettle();
      await _answer(tester, 'Origin', 'Alexanderplatz');
      await _answer(tester, 'Destination', 'Hauptbahnhof');

      expect(await waiting, 'Hauptbahnhof');
      expect(kept, ['Alexanderplatz']);
      expect(find.text('Home'), findsOneWidget);
      expect(find.byType(_Screen, skipOffstage: false), findsOneWidget);
    });

    testWidgets('they close as one: the first never shows on the way out', (
      tester,
    ) async {
      final navigator = await _pumpHome(tester);
      navigator.open(chain());
      await tester.pumpAndSettle();
      await _answer(tester, 'Origin', 'Alexanderplatz');

      Finder screen(String name) => find.byWidgetPredicate(
        (widget) => widget is _Screen && widget.name == name,
        skipOffstage: false,
      );
      final origin = screen('Origin');
      final destination = screen('Destination');
      tester
          .widget<_Screen>(destination)
          .answer(_contextOf(tester, 'Destination'), 'Hauptbahnhof');
      var frames = 0;
      await tester.pump();
      while (destination.evaluate().isNotEmpty) {
        // Covered by the second all the way out, or gone.
        expect(
          tester.getTopLeft(origin).dx,
          tester.getTopLeft(destination).dx,
          reason: 'frame $frames',
        );
        await tester.pump(const Duration(milliseconds: 16));
        frames++;
      }
      expect(frames, greaterThan(10), reason: 'it slid out');
      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('back goes to the first as it was left, and can go on again', (
      tester,
    ) async {
      final navigator = await _pumpHome(tester);
      final waiting = navigator.open(chain());
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), 'Alex');
      await _answer(tester, 'Origin', 'Alexanderplatz');

      await _back(tester);
      expect(find.text('Origin'), findsOneWidget);
      expect(find.text('Alex'), findsOneWidget, reason: 'still typed');

      await _answer(tester, 'Origin', 'Zoo');
      await _answer(tester, 'Destination', 'Hauptbahnhof');
      expect(await waiting, 'Hauptbahnhof');
      expect(kept, ['Alexanderplatz', 'Zoo']);
    });

    testWidgets('back out of both is no answer, with the first one kept', (
      tester,
    ) async {
      final navigator = await _pumpHome(tester);
      final waiting = navigator.open(chain());
      await tester.pumpAndSettle();
      await _answer(tester, 'Origin', 'Alexanderplatz');
      await _back(tester);
      await _back(tester);

      expect(await waiting, isNull);
      expect(kept, ['Alexanderplatz']);
      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('with nothing to go on with, the first stays open', (
      tester,
    ) async {
      final navigator = await _pumpHome(tester);
      navigator.open(chain(goesOn: false));
      await tester.pumpAndSettle();

      await _answer(tester, 'Origin', 'My Location');
      expect(find.text('Origin'), findsOneWidget);
      await _answer(tester, 'Origin', 'Alexanderplatz');
      expect(kept, ['My Location', 'Alexanderplatz']);
    });

    testWidgets('going back while the next is worked out opens nothing', (
      tester,
    ) async {
      final navigator = await _pumpHome(tester);
      final allowed = Completer<Openable<String>>();
      final waiting = navigator.open(
        const _Screen('Origin').followedBy((_) => allowed.future),
      );
      await tester.pumpAndSettle();
      await _answer(tester, 'Origin', 'My Location');

      await _back(tester);
      allowed.complete(const _Screen('Destination'));
      await tester.pumpAndSettle();

      expect(await waiting, isNull);
      expect(find.text('Destination'), findsNothing);
    });

    testWidgets('three in a row work like two, however they are put together', (
      tester,
    ) async {
      final navigator = await _pumpHome(tester);
      const a = _Screen('A');
      const b = _Screen('B');
      const c = _Screen('C');
      for (final chain in [
        a.followedBy((_) => b).followedBy((_) => c),
        a.followedBy((_) => b.followedBy((_) => c)),
      ]) {
        final waiting = navigator.open(chain);
        await tester.pumpAndSettle();
        await _answer(tester, 'A', '1');
        await _answer(tester, 'B', '2');
        await _back(tester);
        expect(find.text('B'), findsOneWidget, reason: 'one step back');
        await _answer(tester, 'B', '2');
        await _answer(tester, 'C', '3');

        expect(await waiting, '3');
        expect(find.text('Home'), findsOneWidget);
        expect(find.byType(_Screen, skipOffstage: false), findsOneWidget);
      }
    });
  });
}

class _Field extends StatelessWidget {
  const _Field();

  @override
  Widget build(BuildContext context) =>
      const SizedBox(width: 200, child: CupertinoTextField());
}
