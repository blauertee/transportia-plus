import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/services/stored_list_store.dart';
import 'package:transportia/utils/app_log.dart';

const _store = StoredListStore<String>(
  key: 'favorites',
  fromJson: _name,
  toJson: _json,
);

String? _name(Map<String, dynamic> json) => json['name'] as String?;
Map<String, dynamic> _json(String name) => {'name': name};

void main() {
  final original = AppLog.sink;
  late List<LogRecord> logged;
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    logged = [];
    AppLog.sink = (record, {required toPlatform}) => logged.add(record);
  });
  tearDown(() => AppLog.sink = original);

  test('logs a list by key and length, never its entries', () async {
    await _store.update((entries) {
      entries.add('Alexanderplatz');
      return true;
    });
    await _store.read();

    expect(logged.map((r) => r.message), [
      'favorites: 1 entries after a change',
      'favorites: read 1 entries',
    ]);
    expect(
      logged.map((r) => r.format()).join(),
      isNot(contains('Alexanderplatz')),
    );
  });

  test('warns of an unreadable list', () async {
    await SharedPreferencesAsync().setString('favorites', '{not a list');

    await _store.read();

    expect(logged.single.level, LogLevel.warning);
    expect(logged.single.message, 'favorites: unreadable, shown as empty');
  });

  test('logs nothing for a change that writes nothing', () async {
    await _store.update((_) => false);
    expect(logged, isEmpty);
  });
}
