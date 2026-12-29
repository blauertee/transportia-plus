import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/screens/appearance_screen.dart';
import 'package:transportia/theme/accent_colors.dart';

import '../support/app_shell.dart';

void main() {
  testWidgets('each accent colour is read out by its name', (tester) async {
    await pumpInAppShell(tester, const AppearanceScreen());

    for (final name in [
      'Teal',
      'Blue',
      'Green',
      'Orange',
      'Red',
      'Purple',
      'Pink',
      'Indigo',
    ]) {
      expect(find.bySemanticsLabel(name), findsOne, reason: name);
    }
    expect(kAccentColors, hasLength(8));
  });
}
