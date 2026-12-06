import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/screens/app_logs_screen.dart';

const List<String> _lines = [
  '12-06 14:02:10.500  4321  4350 I flutter : I/Startup: started',
  '12-06 14:37:59.999  4321  4350 I flutter : W/RoutingService: no route',
];

Future<void> _pump(
  WidgetTester tester,
  Future<List<String>> Function() read,
) async {
  tester.view.physicalSize = const Size(900, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    CupertinoApp(
      home: AppLogsScreen(readLogs: read, now: DateTime(2026, 12, 6, 15)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('says which minutes the logs cover, and shows them', (
    tester,
  ) async {
    await _pump(tester, () async => _lines);

    expect(find.text('Logs from 14:02 to 14:37 today'), findsOneWidget);
    expect(find.text(_lines.last), findsOneWidget);
  });

  testWidgets('copies every line', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await _pump(tester, () async => _lines);

    await tester.tap(find.bySemanticsLabel('Copy'));
    await tester.pump();

    expect(copied, _lines.join('\n'));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('says so when there is nothing', (tester) async {
    await _pump(tester, () async => const []);

    expect(find.text('No logs'), findsOneWidget);
  });

  testWidgets('says so when logcat fails', (tester) async {
    await _pump(tester, () async => throw PlatformException(code: 'logcat'));

    expect(find.text('No logs'), findsOneWidget);
  });
}
