import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/widgets/last_updated_footer.dart';

void main() {
  final now = DateTime.utc(2030, 6, 1, 9);

  Future<void> pump(WidgetTester tester, Duration ago) => tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: LastUpdatedFooter(lastUpdated: now.subtract(ago), now: now),
    ),
  );

  testWidgets('says how long ago, and never 0 minutes', (tester) async {
    for (final (ago, text) in const [
      (Duration.zero, 'Updated just now'),
      (Duration(seconds: 45), 'Updated just now'),
      (Duration(seconds: 59), 'Updated just now'),
      (Duration(seconds: 60), 'Updated 1m ago'),
      (Duration(minutes: 59), 'Updated 59m ago'),
      (Duration(hours: 1), 'Updated 1h ago'),
      (Duration(hours: 24), 'Updated 1d ago'),
    ]) {
      await pump(tester, ago);
      expect(find.text(text), findsOne, reason: '$ago');
    }
  });
}
