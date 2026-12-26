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
/// These two are in the plus and want to be in the T; the third is at home.
const Offset _kInTheWrongOne = Offset(200, 232);
const Offset _kAlsoWrong = Offset(200, 492);
const Offset _kAtHome = Offset(200, 388);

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

    await _tapAll(tester, [_kInTheWrongOne]);
    expect(find.text('3 changes left'), findsOne);

    await _tapAll(tester, [_kAlsoWrong]);
    expect(find.text('Level 2'), findsOne);
    expect(await SharedPreferencesAsync().getInt('game_level'), 2);
  });

  testWidgets('a level is won with the last tap, whatever comes after', (
    tester,
  ) async {
    await _pump(tester, const LogoGameScreen());
    await _tapAll(tester, [_kInTheWrongOne]);
    await tester.tapAt(_kAlsoWrong);
    await tester.pump();
    expect(find.text('All aboard'), findsOne);
    expect(await SharedPreferencesAsync().getInt('game_level'), 2);

    await tester.tap(find.bySemanticsLabel('Start the level again'));
    await tester.pumpAndSettle();
    expect(find.text('Level 2'), findsOne);
  });

  testWidgets('without enough changes left, the level can be tried again', (
    tester,
  ) async {
    await _pump(tester, const LogoGameScreen());

    // Someone at home in the plus, over to the T, back and over again.
    const inTheT = Offset(148, 388);
    await _tapAll(tester, const [_kAtHome, inTheT, _kAtHome]);
    expect(find.text('Not enough changes left'), findsOne);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Level 1'), findsOne);
    expect(find.text('4 changes left'), findsOne);
  });

  testWidgets('a double tap moves one, not their neighbour too', (
    tester,
  ) async {
    await _pump(tester, const LogoGameScreen());
    // On the first in the T's bar, towards the second.
    const offCentre = Offset(60, 284);
    await _tapAll(tester, const [offCentre, offCentre]);
    expect(find.text('3 changes left'), findsOne);
  });

  testWidgets('with two trains to change to, it asks which', (tester) async {
    await SharedPreferencesAsync().setInt('game_level', 6);
    await _pump(tester, const LogoGameScreen());
    expect(find.text('10 changes left'), findsOne);

    await _tapAll(tester, const [Offset(200, 492)]);
    expect(find.text('Tap the train to change to'), findsOne);
    expect(find.text('10 changes left'), findsOne);

    // Between two seats of the train on the right.
    await _tapAll(tester, const [Offset(252, 518)]);
    expect(find.text('Tap the train to change to'), findsNothing);
    expect(find.text('9 changes left'), findsOne);
  });

  testWidgets('goes on where it was left', (tester) async {
    await SharedPreferencesAsync().setInt('game_level', 7);
    await _pump(tester, const LogoGameScreen());
    expect(find.text('Level 7'), findsOne);
  });
}
