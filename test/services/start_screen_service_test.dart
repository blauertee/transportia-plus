import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/services/start_screen_service.dart';
import 'package:transportia/theme/accent_colors.dart';
import 'package:transportia/utils/color_utils.dart';
import 'package:transportia/widgets/app_logo.dart';
import 'package:xml/xml.dart';

const String _kRes = 'android/app/src/main/res';

XmlDocument _resource(String path) =>
    XmlDocument.parse(File('$_kRes/$path').readAsStringSync());

/// The colours of each start screen in a generated file, by style name.
Map<String, Map<String, Color>> _startScreens(String folder) => {
  for (final style in _resource(
    '$folder/start_screens.xml',
  ).findAllElements('style'))
    style.getAttribute('name')!: {
      for (final item in style.findElements('item'))
        item.getAttribute('name')!: parseHexColor(item.innerText)!,
    },
};

/// Where a path of the form `M1,2 L3,4` starts.
Offset _start(String pathData) {
  final [x, y] = pathData.substring(1).split(' ').first.split(',');
  return Offset(double.parse(x), double.parse(y));
}

/// Within the rounding of two programs that mix the same colours.
Matcher _isColor(Color color) => predicate<Color?>(
  (other) =>
      other != null &&
      [
        other.r - color.r,
        other.g - color.g,
        other.b - color.b,
      ].every((difference) => (difference * 255).abs() <= 1.01),
  'is ${colorToHex(color)}',
);

Future<ThemeProvider> _theme({Color? accent, AppThemeMode? mode}) async {
  final theme = ThemeProvider();
  addTearDown(theme.dispose);
  await theme.loaded;
  if (accent != null) await theme.setAccentColor(accent);
  if (mode != null) await theme.setAppThemeMode(mode);
  return theme;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  group('the start screens built into the app', () {
    final byDay = _startScreens('values');
    final byNight = _startScreens('values-night');

    for (final accent in kAccentColors) {
      for (final (mode, screens) in [
        (AppThemeMode.light, byDay),
        (AppThemeMode.dark, byDay),
        (AppThemeMode.system, byDay),
        (AppThemeMode.system, byNight),
      ]) {
        final night = identical(screens, byNight);
        test('have ${colorToHex(accent)}, ${mode.name}'
            '${night ? ' at night' : ''}', () async {
          final theme = await _theme(accent: accent, mode: mode);
          final look = 'StartScreen_${StartScreenService.lookOf(theme)}';
          // What the app looks like then, to take the colours from.
          await theme.setAppThemeMode(
            mode == AppThemeMode.dark || night
                ? AppThemeMode.dark
                : AppThemeMode.light,
          );
          final colors = LogoColors.of(theme);

          final screen = screens[look];
          expect(screen, isNotNull, reason: 'run tool/build_app_icons.py');
          expect(screen!['startGround'], _isColor(colors.ground));
          expect(screen['startT'], _isColor(colors.t));
          expect(screen['startPlus'], _isColor(colors.plus));
          expect(screen['startStop'], _isColor(colors.stop));
          expect(screen.keys, containsAll(['startTTrack', 'startPlusTrack']));
        });
      }
    }

    test('are never kept up for their animation', () {
      // Android leaves a start screen whose animation ends up for at least
      // 400 ms, however soon the app is there. One that repeats for ever
      // counts as having no length.
      final animators = _resource(
        'drawable/start_logo_running.xml',
      ).findAllElements('objectAnimator').toList();

      expect(animators, isNotEmpty);
      for (final animator in animators) {
        expect(animator.getAttribute('android:repeatCount'), 'infinite');
      }
    });

    test('end as they begin, so the loop does not jump', () {
      final moves = {
        for (final target in _resource(
          'drawable/start_logo_running.xml',
        ).findAllElements('target'))
          target.getAttribute('android:name')!: {
            for (final move in target.findAllElements('propertyValuesHolder'))
              move.getAttribute('android:propertyName')!: [
                for (final key in move.findElements('keyframe'))
                  (
                    at: double.parse(key.getAttribute('android:fraction')!),
                    value: double.parse(key.getAttribute('android:value')!),
                  ),
              ],
          },
      };
      for (final move in moves.values.expand((move) => move.values)) {
        expect(move.first.at, 0);
        expect(move.last.at, 1);
        expect(
          move.map((key) => key.at),
          orderedEquals(move.map((key) => key.at).toSet().toList()..sort()),
        );
      }

      // Each clipped group is a track: a train, and the next one behind it,
      // which has to stop right where the first one stood.
      final tracks = _resource('drawable/start_logo.xml')
          .findAllElements('clip-path')
          .map((clip) => clip.parentElement!.findElements('group').single);
      expect(tracks, hasLength(4));
      for (final track in tracks) {
        final [stands, follows, ...] = track
            .findElements('path')
            .map((path) => _start(path.getAttribute('android:pathData')!))
            .toList();
        final MapEntry(key: way, value: keys) =
            moves[track.getAttribute('android:name')]!.entries.single;
        final gone = keys.last.value;
        final moved =
            follows + (way == 'translateX' ? Offset(gone, 0) : Offset(0, gone));
        expect((moved - stands).distance, lessThan(0.02));
      }
    });
  });

  group('telling Android', () {
    const channel = MethodChannel('transportia/start_screen');
    late List<Object?> looks;

    setUp(() {
      looks = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'setLook') looks.add(call.arguments);
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('waits until the app is up, then says what the rider has', () async {
      final theme = await _theme(accent: const Color(0xFFAF52DE));
      StartScreenService.begin(theme);
      await pumpEventQueue();
      expect(looks, isEmpty);

      await StartScreenService.appIsUp();
      await pumpEventQueue();
      expect(looks, ['AF52DE_light']);
    });

    test('says it again only when the look changes', () async {
      final theme = await _theme();
      StartScreenService.begin(theme);
      await StartScreenService.appIsUp();
      await pumpEventQueue();

      await theme.setMapStyle('dark');
      await theme.setAppThemeMode(AppThemeMode.system);
      await theme.setAccentColor(const Color(0xFFFF9500));
      await theme.resetAccentColor();

      expect(looks, [
        '007185_light',
        '007185_system',
        'FF9500_system',
        '007185_system',
      ]);
    });

    test('lets the busy work start once the start screen is gone', () async {
      final gone = Completer<void>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) => gone.future);
      StartScreenService.begin(await _theme());
      unawaited(StartScreenService.appIsUp());
      await pumpEventQueue();
      expect(StartScreenService.isGone.value, isFalse);

      gone.complete();
      await pumpEventQueue();
      expect(StartScreenService.isGone.value, isTrue);
    });

    test('does without where there is no Android', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      final theme = await _theme();
      StartScreenService.begin(theme);
      await StartScreenService.appIsUp();
      await pumpEventQueue();
    });
  });
}
