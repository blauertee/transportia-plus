/// A location fix as a log line: how good and how old it is, never where.
/// `accuracy 12 m, 3 s old`.
///
/// A fix stamped later than [now] (the phone's clock and the GPS's can
/// disagree) counts as fresh rather than as a negative age.
String locationFixLogLine({
  required double accuracyMetres,
  required DateTime timestamp,
  required DateTime now,
}) {
  final age = now.difference(timestamp);
  final seconds = age.isNegative ? 0 : age.inSeconds;
  return 'accuracy ${accuracyMetres.round()} m, ${_age(seconds)} old';
}

String _age(int seconds) {
  if (seconds < Duration.secondsPerMinute) return '$seconds s';
  if (seconds < Duration.secondsPerHour) {
    return '${seconds ~/ Duration.secondsPerMinute} min';
  }
  return '${seconds ~/ Duration.secondsPerHour} h';
}
