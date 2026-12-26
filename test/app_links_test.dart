import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/app.dart';
import 'package:transportia/providers/backend_provider.dart';
import 'package:transportia/screens/shared_trip_screen.dart';

/// A trip from another server: the app asks before it loads one, so the
/// test needs no server.
const _link = 'motis://trip?itineraryId=abc&host=motis.example.org';

/// More than the app takes to draw its first screen and open the link.
const int _kFrames = 6;

void main() {
  testWidgets('a link that opens the app opens its trip once', (tester) async {
    SharedPreferences.setMockInitialValues({});
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final messenger = tester.binding.defaultBinaryMessenger;
    // As the plugin does it: the link that opened the app is there to be
    // asked for, and also the first one the stream hands over.
    const messages = MethodChannel('com.llfbandit.app_links/messages');
    const events = EventChannel('com.llfbandit.app_links/events');
    messenger.setMockMethodCallHandler(messages, (_) async => _link);
    messenger.setMockStreamHandler(
      events,
      MockStreamHandler.inline(onListen: (_, sink) => sink.success(_link)),
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(messages, null);
      messenger.setMockStreamHandler(events, null);
    });

    await tester.pumpWidget(Transportia(backend: BackendProvider()));
    // The link waits for the app's first frames, and its screen for one more.
    // Those after that would show it opened twice.
    for (var i = 0; i < _kFrames; i++) {
      await tester.pump(const Duration(seconds: 1));
    }

    expect(find.byType(SharedTripScreen, skipOffstage: false), findsOneWidget);
  });
}
