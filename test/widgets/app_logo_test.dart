import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/widgets/app_logo.dart';

/// The side of the images `tool/build_app_icons.py` writes.
const double _kSide = 512;

/// The mean difference per channel, of 255, that two renderers of the same
/// shape may show along its edges.
const double _kMaxMeanDifference = 0.5;

Future<Uint8List> _pixels(ui.Image image) async =>
    (await image.toByteData())!.buffer.asUint8List();

Future<Uint8List> _drawn(WidgetTester tester, ThemeProvider theme) async {
  tester.view
    ..physicalSize = const Size.square(_kSide)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final key = GlobalKey();
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: theme,
      child: RepaintBoundary(
        key: key,
        child: const AppLogo(size: _kSide),
      ),
    ),
  );
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  return (await tester.runAsync(
    () async => _pixels(await boundary.toImage()),
  ))!;
}

Future<Uint8List> _built(WidgetTester tester, String name) async =>
    (await tester.runAsync(() async {
      final bytes = File('assets/branding/$name.png').readAsBytesSync();
      final codec = await ui.instantiateImageCodec(bytes);
      return _pixels((await codec.getNextFrame()).image);
    }))!;

double _meanDifference(Uint8List a, Uint8List b) {
  expect(a.length, b.length);
  var sum = 0;
  for (var i = 0; i < a.length; i++) {
    sum += (a[i] - b[i]).abs();
  }
  return sum / a.length;
}

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  for (final (mode, image) in [
    (AppThemeMode.light, 'logo_rounded'),
    (AppThemeMode.dark, 'logo_rounded_dark'),
  ]) {
    testWidgets('matches the ${mode.name} launcher icon', (tester) async {
      final theme = ThemeProvider();
      addTearDown(theme.dispose);
      await theme.setAppThemeMode(mode);

      final drawn = await _drawn(tester, theme);
      final built = await _built(tester, image);

      expect(_meanDifference(drawn, built), lessThan(_kMaxMeanDifference));
    });
  }

  testWidgets('follows a change of accent while it is on screen', (
    tester,
  ) async {
    final theme = ThemeProvider();
    addTearDown(theme.dispose);
    final before = await _drawn(tester, theme);

    await theme.setAccentColor(const Color(0xFFFF9500));
    final after = await _drawn(tester, theme);

    expect(_meanDifference(before, after), greaterThan(10));
  });
}
