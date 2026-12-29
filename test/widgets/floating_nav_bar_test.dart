import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/widgets/floating_nav_bar.dart';

import '../support/app_shell.dart';

void main() {
  testWidgets('each tab is read out by its name, and which one is open', (
    tester,
  ) async {
    final opened = <int>[];
    await pumpInAppShell(
      tester,
      FloatingNavBar(
        currentIndex: 2,
        onIndexChanged: opened.add,
        visibility: 1,
      ),
    );

    const names = ['Search', 'Timetables', 'Saved trips', 'Settings'];
    for (final (index, name) in names.indexed) {
      final tab = find.bySemanticsLabel(name);
      expect(
        tester.getSemantics(tab),
        matchesSemantics(
          label: name,
          isButton: true,
          hasSelectedState: true,
          isSelected: index == 2,
          hasTapAction: true,
        ),
      );
      await tester.tap(tab);
    }
    expect(opened, [0, 1, 2, 3]);
  });
}
