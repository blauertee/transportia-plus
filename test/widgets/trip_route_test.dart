import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:transportia/theme/text_formats.dart';
import 'package:transportia/widgets/trip_route.dart';

Future<void> _pump(
  WidgetTester tester, {
  required String from,
  required String to,
  double width = 400,
  double textScale = 1,
}) => tester.pumpWidget(
  Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: TripRoute(from: from, to: to, style: TextFormats.callout),
        ),
      ),
    ),
  ),
);

void main() {
  final arrow = find.byIcon(LucideIcons.arrowRight);

  testWidgets('short names share a line, the arrow between them', (
    tester,
  ) async {
    await _pump(tester, from: 'Ostkreuz', to: 'Zoo');

    final from = tester.getRect(find.text('Ostkreuz'));
    final to = tester.getRect(find.text('Zoo'));
    final between = tester.getRect(arrow);
    expect(to.top, from.top);
    expect(between.left, greaterThanOrEqualTo(from.right));
    expect(between.right, lessThanOrEqualTo(to.left));
    expect(between.center.dy, closeTo(from.center.dy, 1));
  });

  testWidgets('where they do not fit, the arrow starts the second line', (
    tester,
  ) async {
    await _pump(
      tester,
      from: 'Alexanderplatz',
      to: 'Leipzig, Augustusplatz',
      width: 400,
    );

    final from = tester.getRect(find.text('Alexanderplatz'));
    final to = tester.getRect(find.text('Leipzig, Augustusplatz'));
    expect(to.top, greaterThanOrEqualTo(from.bottom));
    expect(tester.getRect(arrow).left, from.left);
    expect(tester.getRect(arrow).right, lessThan(to.left));
    expect(tester.getRect(arrow).center.dy, closeTo(to.center.dy, 1));
  });

  testWidgets('a destination over two lines keeps clear of the arrow', (
    tester,
  ) async {
    await _pump(
      tester,
      from: 'Ostkreuz',
      to: 'Leipzig, Augustusplatz',
      width: 300,
      textScale: 2,
    );

    // Both of its lines start after the arrow, which stays on the first.
    final to = tester.getRect(find.text('Leipzig, Augustusplatz'));
    final between = tester.getRect(arrow);
    expect(between.right, lessThanOrEqualTo(to.left));
    expect(between.center.dy, lessThan(to.center.dy));
    // As large as the text beside it.
    expect(between.width, 2 * TextFormats.callout.fontSize!);
    expect(tester.takeException(), isNull);
  });

  testWidgets('names longer than the room are cut off, not overflowing', (
    tester,
  ) async {
    await _pump(
      tester,
      from: 'Hauptbahnhof ' * 12,
      to: 'Augustusplatz ' * 12,
      width: 200,
    );

    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(TripRoute)).width, 200);
  });

  testWidgets('is read out as one', (tester) async {
    await _pump(tester, from: 'Ostkreuz', to: 'Zoo');

    expect(find.bySemanticsLabel('Ostkreuz to Zoo'), findsOneWidget);
  });
}
