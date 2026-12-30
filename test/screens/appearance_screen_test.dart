import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/screens/appearance_screen.dart';
import 'package:transportia/theme/accent_colors.dart';

import '../support/app_shell.dart';

void main() {
  testWidgets('each accent colour is read out by its name, and which one is '
      'picked', (tester) async {
    await pumpInAppShell(tester, const AppearanceScreen());

    void expectPicked(String picked) {
      const names = [
        'Teal',
        'Blue',
        'Green',
        'Orange',
        'Red',
        'Purple',
        'Pink',
        'Indigo',
      ];
      expect(kAccentColors, hasLength(names.length));
      for (final name in names) {
        expect(
          tester.getSemantics(find.bySemanticsLabel(name)),
          matchesSemantics(
            label: name,
            isButton: true,
            hasSelectedState: true,
            isSelected: name == picked,
            hasTapAction: true,
          ),
          reason: name,
        );
      }
    }

    expectPicked('Teal');
    await tester.tap(find.bySemanticsLabel('Indigo'));
    await tester.pumpAndSettle();
    expectPicked('Indigo');
  });
}
