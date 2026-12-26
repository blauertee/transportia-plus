import 'dart:developer' as developer;

import 'package:shared_preferences/shared_preferences.dart';

import '../constants/prefs_keys.dart';
import '../utils/app_version.dart';
import 'migrate_1_0_3_to_1_0_4.dart';
import 'migrate_1_0_4_to_1_0_5.dart';
import 'migrate_1_0_5_to_1_0_6.dart';
import 'migrate_1_0_6_to_1_0_7.dart';

/// One step from the storage one version wrote to the next's.
typedef _Step = ({
  String from,
  String to,
  Future<void> Function(SharedPreferencesAsync prefs) run,
});

/// Brings stored preferences up to what the running build expects.
///
/// Storage changes in steps, each from one version to the next that changed
/// it, and an install runs every step between the version that last wrote
/// its storage and the running one, in order. Every push to nightly is a
/// release, and F-Droid users skip updates, so an install may be several
/// steps behind. Run once from `main` before `runApp`: every service reads
/// storage lazily on first use, so anything later is a race.
class StorageMigrations {
  const StorageMigrations._();

  /// Oldest first. A step is dropped only once no install can still be on
  /// its [_Step.from].
  static final List<_Step> _steps = [
    (
      from: MigrateV103ToV104.from,
      to: MigrateV103ToV104.to,
      run: MigrateV103ToV104.run,
    ),
    (
      from: MigrateV104ToV105.from,
      to: MigrateV104ToV105.to,
      run: MigrateV104ToV105.run,
    ),
    (
      from: MigrateV105ToV106.from,
      to: MigrateV105ToV106.to,
      run: MigrateV105ToV106.run,
    ),
    (
      from: MigrateV106ToV107.from,
      to: MigrateV106ToV107.to,
      run: MigrateV106ToV107.run,
    ),
  ];

  static Future<void> run() async {
    try {
      await _migrate(SharedPreferencesAsync());
    } catch (error, stackTrace) {
      // Stale settings beat a launch that never finishes.
      developer.log(
        'Storage migration failed; continuing with storage as found',
        name: 'StorageMigrations',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  static Future<void> _migrate(SharedPreferencesAsync prefs) async {
    final stamp = await prefs.getString(PrefsKeys.storageVersion);
    final current = AppVersion.current;
    if (stamp == current) return;

    final String? stored;
    if (stamp == null) {
      // No stamp: 1.0.3, which never wrote one, or a fresh install. What
      // 1.0.3 left behind tells them apart; a fresh install has nothing to
      // migrate.
      stored = await MigrateV103ToV104.hasTraces(prefs)
          ? MigrateV103ToV104.from
          : null;
    } else {
      stored = stamp;
    }

    if (stored != null) {
      final from = parseVersion(stored);
      final to = parseVersion(current);
      if (from == null || to == null) {
        developer.log(
          'Cannot read storage version $stored or app version $current; '
          'storage left as found',
          name: 'StorageMigrations',
        );
      } else if (compareVersions(from, to) > 0) {
        // A downgraded install. Downgrades are not supported, so leave the
        // data as it is and leave the stamp saying which build wrote it.
        developer.log(
          'Storage was written by $stored, newer than $current; '
          'leaving it alone',
          name: 'StorageMigrations',
        );
        return;
      } else {
        for (final step in _steps) {
          final target = parseVersion(step.to)!;
          if (compareVersions(from, target) >= 0) continue;
          if (compareVersions(target, to) > 0) break;
          await step.run(prefs);
        }
      }
    }
    await prefs.setString(PrefsKeys.storageVersion, current);
  }

  /// The numbers of a version, without what follows a "-" or "+": nightly
  /// builds are named 1.0.5-dev.41 and stamp storage with that, and wrote
  /// the storage of 1.0.5. Null when it isn't a dotted version.
  static List<int>? parseVersion(String version) {
    final base = version.split(RegExp(r'[-+]')).first;
    final parts = <int>[];
    for (final segment in base.split('.')) {
      final value = int.tryParse(segment);
      if (value == null) return null;
      parts.add(value);
    }
    return parts.isEmpty ? null : parts;
  }

  /// Compares dotted versions numerically, so 1.0.10 sorts above 1.0.9. A
  /// missing part counts as 0.
  static int compareVersions(List<int> a, List<int> b) {
    for (var i = 0; i < a.length || i < b.length; i++) {
      final x = i < a.length ? a[i] : 0;
      final y = i < b.length ? b[i] : 0;
      if (x != y) return x.compareTo(y);
    }
    return 0;
  }
}
