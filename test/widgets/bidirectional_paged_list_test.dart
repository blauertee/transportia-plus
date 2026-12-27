import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/widgets/bidirectional_paged_list.dart';
import 'package:transportia/widgets/load_more_button.dart';

/// Pumps a list of [items] anchored at [centerIndex], tall enough that every
/// row and both buttons are laid out.
Future<ScrollController> _pumpList(
  WidgetTester tester, {
  required List<String> items,
  required int centerIndex,
  bool hasPrevious = false,
  bool hasNext = false,
  VoidCallback? onLoadPrevious,
  VoidCallback? onLoadNext,
  Widget? Function(int index)? headingBuilder,
}) async {
  final controller = ScrollController();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: BidirectionalPagedList<String>(
          controller: controller,
          centerKey: const ValueKey('center'),
          items: items,
          centerIndex: centerIndex,
          itemBuilder: (item) =>
              SizedBox(height: 40, child: Text(item, key: ValueKey(item))),
          headingBuilder: headingBuilder,
          hasPrevious: hasPrevious,
          hasNext: hasNext,
          isLoadingPrevious: false,
          isLoadingNext: false,
          onLoadPrevious: onLoadPrevious ?? () {},
          onLoadNext: onLoadNext ?? () {},
        ),
      ),
    ),
  );
  // The sliver above the anchor grows off the top of the viewport and is only
  // built once scrolled to, exactly as it is on the real screens.
  controller.jumpTo(controller.position.minScrollExtent);
  await tester.pump();
  return controller;
}

/// Vertical position of a widget on screen, for asserting reading order.
double _topOf(WidgetTester tester, String text) =>
    tester.getTopLeft(find.byKey(ValueKey(text))).dy;

void main() {
  group('a list that grows at both ends', () {
    testWidgets('reads in order across the anchor', (tester) async {
      await _pumpList(
        tester,
        items: const ['a', 'b', 'c', 'd'],
        centerIndex: 2,
      );

      // The reverse-growth sliver above the anchor lists its items
      // nearest-first, so getting this backwards would print b above a.
      expect(_topOf(tester, 'a'), lessThan(_topOf(tester, 'b')));
      expect(_topOf(tester, 'b'), lessThan(_topOf(tester, 'c')));
      expect(_topOf(tester, 'c'), lessThan(_topOf(tester, 'd')));
    });

    testWidgets('puts See previous above everything', (tester) async {
      await _pumpList(
        tester,
        items: const ['a', 'b', 'c'],
        centerIndex: 2,
        hasPrevious: true,
      );

      expect(find.text('See previous'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('See previous')).dy,
        lessThan(_topOf(tester, 'a')),
      );
    });

    testWidgets('puts Load more below everything', (tester) async {
      await _pumpList(
        tester,
        items: const ['a', 'b', 'c'],
        centerIndex: 1,
        hasNext: true,
      );

      expect(
        tester.getTopLeft(find.text('Load more')).dy,
        greaterThan(_topOf(tester, 'c')),
      );
    });

    testWidgets('offers no buttons when there is nothing more', (tester) async {
      await _pumpList(tester, items: const ['a', 'b'], centerIndex: 1);
      expect(find.text('See previous'), findsNothing);
      expect(find.text('Load more'), findsNothing);
    });

    testWidgets('an anchor at the end still lists everything', (tester) async {
      // Where the first page loads and nothing has been fetched before it.
      await _pumpList(tester, items: const ['a', 'b', 'c'], centerIndex: 0);
      expect(find.byKey(const ValueKey('a')), findsOneWidget);
      expect(_topOf(tester, 'a'), lessThan(_topOf(tester, 'c')));
    });

    for (final (hasPrevious, centerIndex) in [
      (false, 0),
      (true, 0),
      (false, 2),
      (true, 2),
      (true, 3),
    ]) {
      testWidgets('puts each heading over its item, anchored at $centerIndex '
          '${hasPrevious ? 'with' : 'without'} more before', (tester) async {
        Widget heading(int index) => SizedBox(
          height: 20,
          child: Text('h$index', key: ValueKey('h$index')),
        );
        await _pumpList(
          tester,
          items: const ['a', 'b', 'c'],
          centerIndex: centerIndex,
          hasPrevious: hasPrevious,
          headingBuilder: (index) => index == 1 ? null : heading(index),
        );

        final top = _topOf(tester, 'h0');
        expect(_topOf(tester, 'a'), top + 20);
        expect(_topOf(tester, 'b'), top + 60);
        expect(_topOf(tester, 'h2'), top + 100);
        expect(_topOf(tester, 'c'), top + 120);
      });
    }

    testWidgets('an empty list asks for no heading', (tester) async {
      await _pumpList(
        tester,
        items: const [],
        centerIndex: 0,
        hasPrevious: true,
        headingBuilder: (index) => throw StateError('no item $index'),
      );
      expect(find.text('See previous'), findsOneWidget);
    });

    testWidgets('the buttons ask for their own end', (tester) async {
      var loadedPrevious = false;
      var loadedNext = false;
      await _pumpList(
        tester,
        items: const ['a', 'b'],
        centerIndex: 1,
        hasPrevious: true,
        hasNext: true,
        onLoadPrevious: () => loadedPrevious = true,
        onLoadNext: () => loadedNext = true,
      );

      await tester.tap(find.text('See previous'));
      await tester.tap(find.text('Load more'));
      expect(loadedPrevious, isTrue);
      expect(loadedNext, isTrue);
    });
  });

  group('a list that opens on a place within it', () {
    const screen = 600.0;

    /// Rows a, b, c … of 40, [before] of them ahead of the place at 'x'.
    Future<ScrollController> pumpOpening(
      WidgetTester tester, {
      required int before,
      int after = 0,
      bool hasPrevious = false,
      double height = screen,
      ScrollController? controller,
    }) async {
      final scroll = controller ?? ScrollController();
      final items = [
        for (var i = before; i > 0; i--) 'before $i',
        for (var i = 0; i < after; i++) 'after $i',
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              height: height,
              child: BidirectionalPagedList<String>(
                controller: scroll,
                centerKey: const ValueKey('center'),
                items: items,
                centerIndex: before,
                roomFromAnchor: 100,
                itemBuilder: (item) => SizedBox(
                  height: 40,
                  child: Text(item, key: ValueKey(item)),
                ),
                headingBuilder: (index) => index == before
                    ? const SizedBox(
                        height: 20,
                        child: Text('marker', key: ValueKey('marker')),
                      )
                    : null,
                hasPrevious: hasPrevious,
                hasNext: after == 0,
                isLoadingPrevious: false,
                isLoadingNext: false,
                onLoadPrevious: () {},
                onLoadNext: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return scroll;
    }

    testWidgets('has the place near the bottom, under what comes before', (
      tester,
    ) async {
      await pumpOpening(tester, before: 30, after: 5);
      expect(_topOf(tester, 'marker'), screen - 100);
      expect(_topOf(tester, 'before 1'), screen - 140);
      expect(_topOf(tester, 'after 0'), screen - 80);
    });

    testWidgets('starts at the top when less than that comes before', (
      tester,
    ) async {
      await pumpOpening(tester, before: 3, after: 5);
      expect(_topOf(tester, 'before 3'), 0);
      expect(_topOf(tester, 'marker'), 120);
    });

    testWidgets('and when nothing does', (tester) async {
      await pumpOpening(tester, before: 0, after: 5);
      expect(_topOf(tester, 'marker'), 0);
    });

    testWidgets('holds still as pages come in at either end', (tester) async {
      final scroll = await pumpOpening(tester, before: 3);
      final last = _topOf(tester, 'before 1');
      final button = tester.getTopLeft(find.byType(LoadMoreButton)).dy;

      await pumpOpening(tester, before: 3, after: 5, controller: scroll);
      expect(_topOf(tester, 'before 1'), last);
      // The place is where the button was.
      expect(_topOf(tester, 'marker'), button);

      await pumpOpening(tester, before: 40, after: 5, controller: scroll);
      expect(_topOf(tester, 'before 1'), last);
      expect(_topOf(tester, 'marker'), button);
    });

    testWidgets('leaves no gap over it on a screen made taller', (
      tester,
    ) async {
      final scroll = await pumpOpening(
        tester,
        before: 10,
        after: 5,
        height: 300,
      );
      expect(_topOf(tester, 'marker'), 200);
      await pumpOpening(tester, before: 10, after: 5, controller: scroll);
      expect(_topOf(tester, 'before 10'), 0);
    });
  });
}
