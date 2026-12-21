import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/widgets/choice_sheet.dart';
import 'package:transportia/widgets/options/choice_card.dart';

enum _Theme { light, dark, system }

const _choices = [
  ChoiceOption(
    value: _Theme.light,
    label: 'Light',
    icon: LucideIcons.sun,
    subtitle: 'Always light',
  ),
  ChoiceOption(
    value: _Theme.dark,
    label: 'Dark',
    icon: LucideIcons.moon,
    subtitle: 'Always dark',
  ),
  ChoiceOption(
    value: _Theme.system,
    label: 'System',
    icon: LucideIcons.sunMoon,
    subtitle: 'Follows the phone',
  ),
];

/// A [ChoiceCard] that keeps what is picked; returns every change it got.
Future<List<_Theme>> _pump(WidgetTester tester) async {
  final changes = <_Theme>[];
  var selected = _Theme.light;
  await tester.pumpWidget(
    ChangeNotifierProvider<ThemeProvider>(
      create: (_) => ThemeProvider(),
      child: WidgetsApp(
        color: const Color(0xFF000000),
        localizationsDelegates: const [
          DefaultWidgetsLocalizations.delegate,
          DefaultCupertinoLocalizations.delegate,
        ],
        onGenerateRoute: (settings) => PageRouteBuilder<void>(
          settings: settings,
          pageBuilder: (_, _, _) => StatefulBuilder(
            builder: (context, setState) => Align(
              alignment: Alignment.topCenter,
              child: ChoiceCard<_Theme>(
                icon: LucideIcons.sunMoon,
                title: 'App theme',
                choices: _choices,
                selected: selected,
                onChanged: (value) => setState(() {
                  changes.add(value);
                  selected = value;
                }),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return changes;
}

/// The icon segment for [label], by what it reads out.
Finder _segment(String label) => find.bySemanticsLabel(label);

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets('names the picked choice under the setting', (tester) async {
    await _pump(tester);
    expect(find.text('App theme'), findsOne);
    expect(find.text('Light'), findsOne);
  });

  testWidgets('an icon switches straight to its choice', (tester) async {
    final changes = await _pump(tester);
    await tester.tap(_segment('Dark'));
    await tester.pumpAndSettle();
    expect(changes, [_Theme.dark]);
    expect(find.text('Dark'), findsOne);
  });

  testWidgets('the picked icon does nothing', (tester) async {
    final changes = await _pump(tester);
    await tester.tap(_segment('Light'));
    await tester.pumpAndSettle();
    expect(changes, isEmpty);
  });

  testWidgets('the name opens every choice in words, and picks one', (
    tester,
  ) async {
    final changes = await _pump(tester);
    await tester.tap(find.text('App theme'));
    await tester.pumpAndSettle();
    expect(find.byType(ChoiceSheet<_Theme>), findsOne);
    expect(find.text('Follows the phone'), findsOne);

    await tester.tap(find.text('System'));
    await tester.pumpAndSettle();
    expect(find.byType(ChoiceSheet<_Theme>), findsNothing);
    expect(changes, [_Theme.system]);
    expect(find.text('System'), findsOne);
  });

  testWidgets('reads out the setting, the picked choice and each icon', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester);
    expect(
      tester.getSemantics(
        find.bySemanticsLabel(
          'App theme: Light. Show every '
          'choice',
        ),
      ),
      matchesSemantics(
        label: 'App theme: Light. Show every choice',
        isButton: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(_segment('Light')),
      matchesSemantics(
        label: 'Light',
        isButton: true,
        hasSelectedState: true,
        isSelected: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(_segment('Dark')),
      matchesSemantics(
        label: 'Dark',
        isButton: true,
        hasSelectedState: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });
}
