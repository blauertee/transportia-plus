import 'dart:math' as math;

/// Metres in a kilometre.
const double kMetresPerKilometre = 1000;

/// A distance in metres as kilometres, the only unit the app ever prints one
/// in. [decimals] is two where the number stands alone and one where it sits
/// in a chip beside other figures.
String formatDistanceKm(double metres, {int decimals = 2}) =>
    '${(metres / kMetresPerKilometre).toStringAsFixed(decimals)} km';

/// The minutes [way] takes on foot, by bike or by car, rounded down as every
/// duration is: from 06:06 to 06:14 are 8, also with some seconds more. Less
/// than one still takes one.
int wayMinutes(Duration way) =>
    way == Duration.zero ? 0 : math.max(1, way.inMinutes);

/// A duration as the app prints one everywhere: "10m", "1h 5m"; past a
/// day "1d 5h", and from two days on whole days only, "3d". Minutes stop
/// mattering once it is days away, and hours once it is several.
String formatDuration(int seconds) {
  if (seconds < 0) {
    return 'N/A';
  }

  final days = seconds ~/ Duration.secondsPerDay;
  final hours = (seconds % Duration.secondsPerDay) ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;

  if (days >= 2) return '${days}d';
  if (days == 1) return '1d ${hours}h';
  if (hours > 0) return '${hours}h ${minutes}m';
  return '${minutes}m';
}
