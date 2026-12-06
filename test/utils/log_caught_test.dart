import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/utils/app_log.dart';
import 'package:transportia/utils/log_caught.dart';

void main() {
  final original = AppLog.sink;
  tearDown(() => AppLog.sink = original);

  test('logs a warning with the error, its stack and what failed', () {
    final logged = <LogRecord>[];
    AppLog.sink = (record, {required toPlatform}) => logged.add(record);
    final error = StateError('gone');
    final stack = StackTrace.current;

    logCaught(error, stack, name: 'MapScreen', context: 'loading vehicles');

    final record = logged.single;
    expect(record.level, LogLevel.warning);
    expect(record.name, 'MapScreen');
    expect(record.message, 'Caught: loading vehicles');
    expect(record.error, error);
    expect(record.stackTrace, stack);
  });

  test('takes a missing stack', () {
    StackTrace? seen = StackTrace.current;
    AppLog.sink = (record, {required toPlatform}) => seen = record.stackTrace;

    logCaught('plain', null, name: 'X', context: 'y');

    expect(seen, isNull);
  });

  test('a failure the rider was told about is an error', () {
    final logged = <LogRecord>[];
    AppLog.sink = (record, {required toPlatform}) => logged.add(record);

    logShownFailure(StateError('x'), null, name: 'T', context: 'loading');

    expect(logged.single.level, LogLevel.error);
    expect(logged.single.message, 'Failed, and the rider was told: loading');
  });
}
