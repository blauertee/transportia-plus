import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/utils/app_log.dart';

/// An error that cannot even say what it is.
class _Unprintable implements Exception {
  @override
  String toString() => throw StateError('no words');
}

void main() {
  final originalSink = AppLog.sink;
  final originalLevel = AppLog.level;
  tearDown(() {
    AppLog.sink = originalSink;
    AppLog.level = originalLevel;
  });

  List<(LogLevel, bool)> capture() {
    final seen = <(LogLevel, bool)>[];
    AppLog.sink = (record, {required toPlatform}) =>
        seen.add((record.level, toPlatform));
    return seen;
  }

  void logOneOfEach() {
    AppLog.error('T', 'e');
    AppLog.warning('T', 'w');
    AppLog.info('T', 'i');
    AppLog.debug('T', 'd');
  }

  test('the release level sends only errors and warnings to the platform', () {
    final seen = capture();
    AppLog.level = AppLog.releaseDefault;

    logOneOfEach();

    expect(seen, [
      (LogLevel.error, true),
      (LogLevel.warning, true),
      (LogLevel.info, false),
      (LogLevel.debug, false),
    ]);
  });

  test('the lowest level sends everything, the highest only errors', () {
    final seen = capture();

    AppLog.level = LogLevel.debug;
    logOneOfEach();
    AppLog.level = LogLevel.error;
    logOneOfEach();

    expect(seen.take(4).every((s) => s.$2), isTrue);
    expect(seen.skip(4).map((s) => s.$2), [true, false, false, false]);
  });

  test('formats a line as logcat shows levels, with error and stack', () {
    final stack = StackTrace.fromString('#0 main');
    final record = LogRecord(
      level: LogLevel.warning,
      name: 'RoutingService',
      message: 'no route',
      error: StateError('gone'),
      stackTrace: stack,
    );

    expect(
      record.format(),
      'W/RoutingService: no route\n  error: Bad state: gone\n#0 main',
    );
    expect(
      const LogRecord(level: LogLevel.info, name: 'X', message: 'y').format(),
      'I/X: y',
    );
  });

  test('reads stored level names back, and nothing else', () {
    for (final level in LogLevel.values) {
      expect(LogLevel.fromName(level.name), level);
    }
    expect(LogLevel.fromName('verbose'), isNull);
    expect(LogLevel.fromName(null), isNull);
  });

  test('never throws, even when logging does', () {
    AppLog.sink = (record, {required toPlatform}) =>
        throw StateError('the log is broken');

    expect(() => AppLog.error('X', 'y'), returnsNormally);
  });

  test('never throws through the real log, for an error that cannot print', () {
    AppLog.level = LogLevel.debug;
    expect(
      () => AppLog.warning(
        'X',
        'an unprintable error',
        error: _Unprintable(),
        stackTrace: StackTrace.current,
      ),
      returnsNormally,
    );
  });
}
