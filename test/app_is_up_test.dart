import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';
import 'package:transportia/app.dart';
import 'package:transportia/providers/backend_provider.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/welcome_screen.dart';
import 'package:transportia/widgets/offline_banner_shell.dart';
import 'package:transportia/widgets/route_bottom_card.dart';

import 'support/fake_map.dart';

/// Storage that answers nothing until [open] completes.
base class _SlowStorage extends InMemorySharedPreferencesAsync {
  _SlowStorage(super.data) : super.withData();

  final Completer<void> open = Completer<void>();

  @override
  Future<bool?> getBool(String key, SharedPreferencesOptions options) async {
    await open.future;
    return super.getBool(key, options);
  }

  @override
  Future<Map<String, Object>> getPreferences(
    GetPreferencesParameters parameters,
    SharedPreferencesOptions options,
  ) async {
    await open.future;
    return super.getPreferences(parameters, options);
  }
}

void main() {
  const channel = MethodChannel('transportia/start_screen');

  testWidgets('the start screen goes once the app is there, in its theme', (
    tester,
  ) async {
    // What is on the screen when Android is told to take the start screen
    // away: that is what the rider sees next.
    Color? page;
    var hasScreen = false;
    final calls = <(String, Object?)>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add((call.method, call.arguments));
      if (call.method != 'appIsUp') return null;
      hasScreen = find.byType(WelcomeScreen).evaluate().isNotEmpty;
      page = tester
          .widget<ColoredBox>(
            find
                .ancestor(
                  of: find.byType(OfflineBannerShell),
                  matching: find.byType(ColoredBox),
                )
                .first,
          )
          .color;
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    // Literal keys, as a release wrote them.
    final storage = _SlowStorage({'app_theme': 'dark'});
    SharedPreferencesAsyncPlatform.instance = storage;

    await tester.pumpWidget(Transportia(backend: BackendProvider()));
    await tester.pump(const Duration(seconds: 1));
    expect(calls, isEmpty, reason: 'the page is still empty');
    // Anything painted would take the start screen away.
    expect(tester.binding.sendFramesToEngine, isFalse);

    storage.open.complete();
    for (var frame = 0; frame < 3; frame++) {
      await tester.pump();
    }

    expect(calls, [('appIsUp', null), ('setLook', '007185_dark')]);
    expect(hasScreen, isTrue);
    expect(page, ThemeProvider.darkBackground);
  });

  testWidgets('the search does not move once it is seen', (tester) async {
    // So low that the search cannot rest where it would first guess.
    tester.view.physicalSize = const Size(400, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // The test font's letters are twice as wide as real ones.
    tester.platformDispatcher.textScaleFactorTestValue = 0.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    useFakeMap(FakeMap());
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({'welcome_seen': true});

    // Frames nobody sees yet are left out.
    final seenAt = <double>[];
    tester.binding.addPersistentFrameCallback((_) {
      final search = find.byType(BottomCard).evaluate();
      if (!tester.binding.sendFramesToEngine || search.isEmpty) return;
      final card = search.single.renderObject! as RenderBox;
      seenAt.add(card.localToGlobal(Offset.zero).dy);
    });

    await tester.pumpWidget(Transportia(backend: BackendProvider()));
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    expect(seenAt, isNotEmpty);
    expect(seenAt.toSet(), hasLength(1));
  });
}
