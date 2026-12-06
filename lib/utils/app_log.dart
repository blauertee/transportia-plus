import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

/// How much the app writes to the platform log, most severe first: each level
/// includes the ones before it.
enum LogLevel {
  error(1000),
  warning(900),
  info(800),
  debug(500);

  const LogLevel(this.developerValue);

  /// The level `dart:developer` takes, on `package:logging`'s scale, so
  /// DevTools can filter by it.
  final int developerValue;

  /// The single letter logcat uses for the same level.
  String get letter => name[0].toUpperCase();

  /// Whether a line at [level] is written when this is the chosen level.
  bool includes(LogLevel level) => level.index <= index;

  /// Reads a stored [name] back; anything unknown is null.
  static LogLevel? fromName(String? name) {
    for (final level in values) {
      if (level.name == name) return level;
    }
    return null;
  }
}

/// One line for the log, as [AppLog] hands it to its sink.
@immutable
class LogRecord {
  const LogRecord({
    required this.level,
    required this.name,
    required this.message,
    this.error,
    this.stackTrace,
  });

  final LogLevel level;

  /// The part of the app it comes from, e.g. `RoutingService`.
  final String name;
  final String message;
  final Object? error;
  final StackTrace? stackTrace;

  /// The text the platform log gets: `W/RoutingService: message`, then the
  /// error and stack on lines of their own.
  String format() {
    final buffer = StringBuffer('${level.letter}/$name: $message');
    if (error != null) buffer.write('\n  error: $error');
    if (stackTrace != null) buffer.write('\n$stackTrace');
    return buffer.toString();
  }
}

/// The app's log. Every line goes to `dart:developer`, which DevTools reads
/// in debug and profile builds; lines at or above [level] also go to the
/// platform log (logcat on Android), the only log release builds have.
///
/// Logs can hold searched places and coordinates. They stay on the device;
/// the rider decides whether to copy them out (Settings → Advanced).
class AppLog {
  const AppLog._();

  /// What release builds write: enough to see what failed, quiet otherwise.
  static const LogLevel releaseDefault = LogLevel.warning;

  /// Debug builds are for finding out what happened, so they write it all.
  static const LogLevel defaultLevel = kDebugMode
      ? LogLevel.debug
      : releaseDefault;

  /// The chosen level, set from storage at start-up
  /// (`LogLevelService.load`) and from the advanced settings.
  static LogLevel level = defaultLevel;

  /// Where the lines go. Replaced in tests, to see what was logged.
  @visibleForTesting
  static void Function(LogRecord record, {required bool toPlatform}) sink =
      _write;

  static void _write(LogRecord record, {required bool toPlatform}) {
    developer.log(
      record.message,
      name: record.name,
      level: record.level.developerValue,
      error: record.error,
      stackTrace: record.stackTrace,
    );
    // `print` is the one channel that reaches logcat in release builds;
    // debugPrint queues long output instead of dropping it.
    if (toPlatform) debugPrint(record.format());
  }

  static void error(
    String name,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) => _log(LogLevel.error, name, message, error, stackTrace);

  static void warning(
    String name,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) => _log(LogLevel.warning, name, message, error, stackTrace);

  static void info(
    String name,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) => _log(LogLevel.info, name, message, error, stackTrace);

  static void debug(
    String name,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) => _log(LogLevel.debug, name, message, error, stackTrace);

  /// Never throws: logging runs inside catch blocks, where a throw would
  /// replace the error being handled with one about logging it.
  static void _log(
    LogLevel at,
    String name,
    String message,
    Object? error,
    StackTrace? stackTrace,
  ) {
    try {
      sink(
        LogRecord(
          level: at,
          name: name,
          message: message,
          error: error,
          stackTrace: stackTrace,
        ),
        toPlatform: level.includes(at),
      );
    } catch (_) {
      // Logging was the last thing to try; there is nowhere left to say so.
    }
  }
}
