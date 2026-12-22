import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oktoast/oktoast.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/models/backup.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/backup_screen.dart';
import 'package:transportia/services/file_exchange.dart';
import 'package:transportia/utils/app_version.dart';
import 'package:transportia/widgets/restore_backup_dialog.dart';

import '../support/fake_file_exchange.dart';

/// Another phone's backup: three saved places, a dark theme.
PickedFile _backupFile({String version = '1.0.6', String? savedTrips}) =>
    PickedFile(
      name: 'transportia-backup-2026-12-14.json',
      bytes: Backup(
        storageVersion: version,
        madeAt: DateTime.utc(2026, 12, 14, 12),
        values: {
          'app_theme': 'dark',
          'favorite_places': '[{"id":"a"},{"id":"b"},{"id":"c"}]',
          'saved_trips': ?savedTrips,
        },
      ).encode(),
    );

/// This phone's storage, literal key names as 1.0.6 stores them.
Future<void> _seedPhone() async {
  final prefs = SharedPreferencesAsync();
  await prefs.setString('storage_version', '1.0.6');
  await prefs.setString('app_theme', 'light');
  await prefs.setString('favorite_places', '[{"id":"mine"}]');
  await prefs.setString('saved_trips', '[{"id":"t1"},{"id":"t2"}]');
}

Future<void> _pump(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(900, 2200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ChangeNotifierProvider<ThemeProvider>(
      create: (_) => ThemeProvider(),
      child: OKToast(child: CupertinoApp(home: screen)),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

/// Taps the dialog's Restore, not the section of the same name.
Future<void> _confirmRestore(WidgetTester tester) async {
  await tester.tap(
    find.descendant(
      of: find.byType(RestoreBackupDialog),
      matching: find.text('Restore'),
    ),
  );
  await tester.pumpAndSettle();
}

/// Lets a toast run out, so no timer outlives the test.
Future<void> _outlastToast(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 10));
  await tester.pumpAndSettle();
  await tester.pump(const Duration(days: 2));
}

void main() {
  late FakeFileExchange files;
  late FakeAppRestart restart;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    AppVersion.setForTesting('1.0.6');
    files = FakeFileExchange();
    restart = FakeAppRestart();
  });
  tearDown(() => AppVersion.setForTesting(null));

  testWidgets('counts what a backup made now would hold', (tester) async {
    await _seedPhone();
    await _pump(tester, BackupScreen(files: files, restart: restart));

    expect(find.text('Saved places'), findsOne);
    final counts = tester
        .widgetList<Text>(find.byType(Text))
        .map((text) => text.data)
        .toList();
    expect(
      counts,
      containsAllInOrder(['Saved places', '1', 'Saved trips', '2']),
    );
  });

  testWidgets('counts a trip once whatever its plans, here and in the file', (
    tester,
  ) async {
    await _seedPhone();
    await SharedPreferencesAsync().setString(
      'saved_trips',
      '[{"id":"a","group":"a","letter":"A"},{"id":"b","group":"a","letter":"B"},'
          '{"id":"c","group":"c","letter":"A"},{"id":"d","group":"c","letter":"B"}]',
    );
    files.next = _backupFile(
      savedTrips:
          '[{"id":"x","group":"x","letter":"A"},'
          '{"id":"y","group":"x","letter":"B"}]',
    );
    await _pump(tester, BackupScreen(files: files, restart: restart));

    List<String?> textsIn(Type widget) => tester
        .widgetList<Text>(
          find.descendant(of: find.byType(widget), matching: find.byType(Text)),
        )
        .map((text) => text.data)
        .toList();

    final onScreen = textsIn(BackupContentsCard);
    expect(onScreen[onScreen.indexOf('Saved trips') + 1], '2');

    await _tap(tester, 'Restore backup');

    final inDialog = textsIn(RestoreBackupDialog);
    final row = inDialog.indexOf('Saved trips');
    expect(inDialog.sublist(row + 1, row + 3), ['2', '1']);
  });

  testWidgets('export hands a backup of this phone to the share sheet', (
    tester,
  ) async {
    await _seedPhone();
    await _pump(tester, BackupScreen(files: files, restart: restart));

    await _tap(tester, 'Export backup');

    final file = files.shared.single;
    expect(file.fileName, startsWith('transportia-backup-'));
    expect(file.fileName, endsWith('.json'));
    expect(file.mimeType, 'application/json');
    final backup = Backup.decode(file.bytes);
    expect(backup.storageVersion, '1.0.6');
    expect(backup.values['app_theme'], 'light');
    expect(backup.summary.savedTrips, 2);
  });

  testWidgets('restore asks first, then replaces everything and restarts', (
    tester,
  ) async {
    await _seedPhone();
    files.next = _backupFile();
    await _pump(tester, BackupScreen(files: files, restart: restart));

    await _tap(tester, 'Restore backup');

    expect(find.byType(RestoreBackupDialog), findsOne);
    expect(find.text('Made 14 Dec 2026 · 1.0.6'), findsOne);
    await _confirmRestore(tester);

    final stored = await SharedPreferencesAsync().getAll();
    expect(stored['app_theme'], 'dark');
    expect(stored['favorite_places'], '[{"id":"a"},{"id":"b"},{"id":"c"}]');
    expect(stored.containsKey('saved_trips'), isFalse);
    expect(restart.restarts, 1);
  });

  testWidgets('cancelling the restore changes nothing', (tester) async {
    await _seedPhone();
    final before = await SharedPreferencesAsync().getAll();
    files.next = _backupFile();
    await _pump(tester, BackupScreen(files: files, restart: restart));

    await _tap(tester, 'Restore backup');
    await _tap(tester, 'Cancel');

    expect(find.byType(RestoreBackupDialog), findsNothing);
    expect(await SharedPreferencesAsync().getAll(), before);
    expect(restart.restarts, 0);
  });

  testWidgets('where the app cannot restart itself, says to reopen it', (
    tester,
  ) async {
    restart = FakeAppRestart(canRestart: false);
    files.next = _backupFile();
    await _pump(tester, BackupScreen(files: files, restart: restart));

    await _tap(tester, 'Restore backup');
    await _confirmRestore(tester);

    expect(find.text('Restored. Close and reopen the app to see it'), findsOne);
    await _outlastToast(tester);
  });

  final refusals = {
    'a backup from a newer version': (
      _backupFile(version: '1.0.9'),
      'Made by a newer version: update the app to restore it',
    ),
    'a file that is no backup': (
      PickedFile(name: 'places.kml', bytes: utf8.encode('<kml/>')),
      'Not a Transportia+ backup',
    ),
  };
  for (final MapEntry(key: name, value: (file, message)) in refusals.entries) {
    testWidgets('refuses $name without asking', (tester) async {
      await _seedPhone();
      final before = await SharedPreferencesAsync().getAll();
      files.next = file;
      await _pump(tester, BackupScreen(files: files, restart: restart));

      await _tap(tester, 'Restore backup');

      expect(find.text(message), findsOne);
      expect(find.byType(RestoreBackupDialog), findsNothing);
      expect(await SharedPreferencesAsync().getAll(), before);
      await _outlastToast(tester);
    });
  }
}
