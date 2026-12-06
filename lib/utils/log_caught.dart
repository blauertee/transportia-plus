import 'app_log.dart';

/// Leaves a trace of an [error] a catch block recovers from, so a failure
/// the rider never sees can still be found: what failed ([context]), in
/// which part of the app ([name], as [AppLog] names it elsewhere).
///
/// A warning: the app recovered, but something did fail. Never throws, as
/// [AppLog] never does.
void logCaught(
  Object error,
  StackTrace? stackTrace, {
  required String name,
  required String context,
}) => AppLog.warning(
  name,
  'Caught: $context',
  error: error,
  stackTrace: stackTrace,
);

/// Like [logCaught], for a failure the rider is told about (a toast, an
/// error on screen): an error, since what the rider saw should be easy to
/// find in the log.
void logShownFailure(
  Object error,
  StackTrace? stackTrace, {
  required String name,
  required String context,
}) => AppLog.error(
  name,
  'Failed, and the rider was told: $context',
  error: error,
  stackTrace: stackTrace,
);
