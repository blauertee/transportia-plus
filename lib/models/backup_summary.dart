/// What a backup holds, or would hold if made now: enough to say what a
/// restore replaces, without reading every list.
class BackupSummary {
  const BackupSummary({
    required this.savedPlaces,
    required this.savedTrips,
    required this.recentTrips,
    this.madeAt,
    this.appVersion,
  });

  final int savedPlaces;

  /// Trips as the Saved tab lists them: one each, however many plans.
  final int savedTrips;

  /// Recent trips and the places recently searched for, together.
  final int recentTrips;

  /// When the backup was made. Null for what is on this phone now.
  final DateTime? madeAt;

  /// The app version that made the backup, as its storage stamp has it.
  /// Null for what is on this phone now.
  final String? appVersion;
}
