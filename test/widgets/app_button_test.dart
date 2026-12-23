import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/widgets/app_toggle_switch.dart';
import 'package:transportia/widgets/buttons/app_button.dart';
import 'package:transportia/widgets/toggle_card.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  String theme = 'light',
}) async {
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.withData({'app_theme': theme});
  await tester.pumpWidget(
    ChangeNotifierProvider<ThemeProvider>(
      create: (_) => ThemeProvider(),
      child: CupertinoApp(
        home: Consumer<ThemeProvider>(
          // Rebuilt with the theme, as the app's own shell does.
          builder: (_, theme, _) => Center(
            key: ValueKey(theme.isDark),
            child: SizedBox(width: 300, child: child),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a button is tall enough to hit, and answers a tap', (
    tester,
  ) async {
    var taps = 0;
    await _pump(
      tester,
      AppButton.primary(label: 'Search', onTap: () => taps++),
    );

    expect(tester.getSize(find.byType(AppButton)), const Size(300, 48));
    await tester.tap(find.text('Search'));
    expect(taps, 1);
  });

  testWidgets('a button with nothing to do yet is announced as off', (
    tester,
  ) async {
    await _pump(tester, const AppButton.primary(label: 'Add', onTap: null));

    expect(
      tester.getSemantics(find.text('Add')),
      matchesSemantics(
        label: 'Add',
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
      ),
    );
  });

  for (final (theme, isDarkText) in [('light', false), ('dark', true)]) {
    testWidgets('a filled button\'s label reads on the $theme accent', (
      tester,
    ) async {
      await _pump(
        tester,
        AppButton.primary(label: 'Search', onTap: () {}),
        theme: theme,
      );

      final label = tester.widget<Text>(find.text('Search')).style!.color!;
      expect(label.computeLuminance() < 0.5, isDarkText);
    });
  }

  testWidgets('a switch\'s whole card turns it, once per tap', (tester) async {
    final changes = <bool>[];
    await _pump(
      tester,
      ToggleCard(
        icon: CupertinoIcons.map,
        title: 'Show maps',
        subtitle: 'On every screen',
        value: false,
        onChanged: changes.add,
      ),
    );

    await tester.tap(find.text('Show maps'));
    expect(changes, [true]);
    await tester.tap(find.byType(AppToggleSwitch));
    expect(changes, [true, true]);
  });
}
