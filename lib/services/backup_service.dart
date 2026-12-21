import 'package:shared_preferences/shared_preferences.dart';

import '../constants/prefs_keys.dart';
import '../migrations/storage_migrations.dart';
import '../models/backup.dart';
import '../utils/app_log.dart';
import '../utils/app_version.dart';
import 'calendar_sync_service.dart';

const String _kLog = 'BackupService';

/// A backup this build cannot restore: it was made by a later version,
/// whose storage this one does not know.
class BackupFromNewerVersion implements Exception {
  const BackupFromNewerVersion(this.version);

  final String version;

  @override
  String toString() => 'BackupFromNewerVersion: $version';
}

/// Makes a [Backup] of everything stored, and puts one back in its place.
class BackupService {
  const BackupService._();

  /// What belongs to this phone rather than to the rider, and so neither
  /// leaves in a backup nor is replaced by one: the calendar's ids are
  /// this phone's, the rest is a cache. The storage stamp travels in the
  /// backup's header instead.
  static const Set<String> _staysOnPhone = {
    PrefsKeys.storageVersion,
    PrefsKeys.calendarSyncWanted,
    PrefsKeys.calendarSyncCalendar,
    PrefsKeys.calendarSyncOwnCalendar,
    PrefsKeys.calendarSyncEvents,
    PrefsKeys.rentalCatalogue,
    PrefsKeys.lastGpsLat,
    PrefsKeys.lastGpsLng,
  };

  /// Everything stored now that belongs to the rider.
  static Future<Backup> snapshot({required DateTime now}) async {
    final prefs = SharedPreferencesAsync();
    final all = await prefs.getAll();
    final stamp = await prefs.getString(PrefsKeys.storageVersion);
    final values = <String, Object>{
      for (final MapEntry(:key, :value) in all.entries)
        if (value != null && !_staysOnPhone.contains(key))
          // A string list may come back typed as a list of objects.
          key: value is List ? List<String>.from(value) : value,
    };
    AppLog.info(_kLog, 'Snapshot of ${values.length} value(s)');
    return Backup(
      storageVersion: stamp ?? AppVersion.current,
      madeAt: now,
      values: values,
    );
  }

  /// Whether [backup] was made by a version later than this one, which
  /// [restore] refuses.
  static bool isFromNewerVersion(Backup backup) {
    final made = StorageMigrations.parseVersion(backup.storageVersion);
    final running = StorageMigrations.parseVersion(AppVersion.current);
    if (made == null || running == null) return made == null;
    return StorageMigrations.compareVersions(made, running) > 0;
  }

  /// Replaces what the rider keeps with what [backup] holds, then brings
  /// it up to this version through the migrations.
  ///
  /// Calendar sync is switched off, leaving its events where they are: the
  /// events it wrote are for trips the backup replaces. Everything else
  /// in [_staysOnPhone] stays. What was read into memory before is stale
  /// afterwards; the app restarts.
  ///
  /// Throws [BackupFromNewerVersion], with nothing changed, for a backup
  /// a later version made.
  static Future<void> restore(Backup backup) async {
    if (isFromNewerVersion(backup)) {
      throw BackupFromNewerVersion(backup.storageVersion);
    }
    AppLog.info(
      _kLog,
      'Restoring ${backup.values.length} value(s) from '
      '${backup.storageVersion}',
    );
    if (await CalendarSyncService.isWanted()) {
      await CalendarSyncService.disable(remove: false);
    }
    final prefs = SharedPreferencesAsync();
    // Written first and stale keys removed after, so a restore cut short
    // leaves the backup's values rather than none.
    for (final MapEntry(:key, :value) in backup.values.entries) {
      if (_staysOnPhone.contains(key)) continue;
      await _write(prefs, key, value);
    }
    for (final key in await prefs.getKeys()) {
      if (_staysOnPhone.contains(key) || backup.values.containsKey(key)) {
        continue;
      }
      await prefs.remove(key);
    }
    await prefs.setString(PrefsKeys.storageVersion, backup.storageVersion);
    await StorageMigrations.run();
  }

  static Future<void> _write(
    SharedPreferencesAsync prefs,
    String key,
    Object value,
  ) => switch (value) {
    String() => prefs.setString(key, value),
    bool() => prefs.setBool(key, value),
    int() => prefs.setInt(key, value),
    double() => prefs.setDouble(key, value),
    List<String>() => prefs.setStringList(key, value),
    _ => Future<void>.value(),
  };
}
