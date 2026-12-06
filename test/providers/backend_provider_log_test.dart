import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_endpoint.dart';
import 'package:transportia/providers/backend_provider.dart';
import 'package:transportia/utils/app_log.dart';

void main() {
  final original = AppLog.sink;
  late List<LogRecord> logged;
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    logged = [];
    AppLog.sink = (record, {required toPlatform}) => logged.add(record);
  });
  tearDown(() {
    AppLog.sink = original;
    BackendProvider.instance?.dispose();
  });

  test('sums up the defaults', () {
    expect(
      BackendProvider().logSummary,
      'default server, API v6, 0 endpoint override(s), place details on',
    );
  });

  test('calls a server of the rider\'s own custom, never by name', () async {
    final backend = BackendProvider();
    await backend.setHost('motis.example.org');
    await backend.setNominatimHost('nominatim.example.org');
    await backend.setEndpointVersion(TransitousEndpoint.plan, 'v5');

    expect(
      backend.logSummary,
      'custom server, API v6, 1 endpoint override(s), place details on '
      '(custom Nominatim)',
    );
    expect(logged.map((r) => r.message), [
      'Server set to the custom one',
      'Nominatim set to the custom one',
      'plan pinned to v5',
    ]);
    expect(
      logged.map((r) => r.format()).join(),
      isNot(contains('example.org')),
    );
  });

  test('logs nothing for a setting left as it was', () async {
    final backend = BackendProvider();
    await backend.setPlaceDetailsEnabled(true);
    await backend.setApiVersion('v6');
    expect(logged, isEmpty);
  });
}
