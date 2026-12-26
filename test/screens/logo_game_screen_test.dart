import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/logo_game_screen.dart';
import 'package:transportia/screens/settings_screen.dart';
import 'package:transportia/widgets/app_logo.dart';

const Size _kPhone = Size(400, 860);

/// The first level on [_kPhone]: 52 wide lanes around the board's middle.
/// Whoever is in the T's stem and in the plus's are each in the wrong one.
const Offset _kInTheT = Offset(148, 388);
const Offset _kInThePlus = Offset(200, 388);
const Offset _kAtHome = Offset(148, 544);

Future<void> _pump(WidgetTester tester, Widget screen) async {
  tester.view
    ..physicalSize = _kPhone
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => ThemeProvider(),
      child: CupertinoApp(home: screen),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapAll(WidgetTester tester, List<Offset> places) async {
  for (final place in places) {
    await tester.tapAt(place);
    await tester.pumpAndSettle();
  }
}

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets('five taps on the logo open it', (tester) async {
    await _pump(tester, const SettingsScreen());
    await tester.ensureVisible(find.byType(AppLogo));
    await tester.pumpAndSettle();

    for (var i = 0; i < 4; i++) {
      await tester.tap(find.byType(AppLogo));
    }
    await tester.pumpAndSettle();
    expect(find.byType(LogoGameScreen), findsNothing);

    await tester.tap(find.byType(AppLogo));
    await tester.pumpAndSettle();
    expect(find.text('Level 1'), findsOne);
  });

  testWidgets('taps far apart do not', (tester) async {
    await _pump(tester, const SettingsScreen());
    await tester.ensureVisible(find.byType(AppLogo));
    for (var i = 0; i < 8; i++) {
      await tester.tap(find.byType(AppLogo));
      await tester.pump(const Duration(seconds: 2));
    }
    expect(find.byType(LogoGameScreen), findsNothing);
  });

  testWidgets('with everyone in the right train, the next level comes', (
    tester,
  ) async {
    await _pump(tester, const LogoGameScreen());
    expect(find.text('4 changes left'), findsOne);

    await _tapAll(tester, [_kInTheT]);
    expect(find.text('3 changes left'), findsOne);

    await _tapAll(tester, [_kInThePlus]);
    expect(find.text('Level 2'), findsOne);
    expect(await SharedPreferencesAsync().getInt('game_level'), 2);
  });

  testWidgets('without changes left, the level can be tried again', (
    tester,
  ) async {
    await _pump(tester, const LogoGameScreen());

    // Someone at home in the T, over to the plus and back, twice.
    await _tapAll(tester, const [
      _kAtHome,
      Offset(200, 492),
      Offset(148, 492),
      Offset(200, 492),
    ]);
    expect(find.text('No changes left'), findsOne);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Level 1'), findsOne);
    expect(find.text('4 changes left'), findsOne);
  });

  testWidgets('goes on where it was left', (tester) async {
    await SharedPreferencesAsync().setInt('game_level', 7);
    await _pump(tester, const LogoGameScreen());
    expect(find.text('Level 7'), findsOne);
  });
}
