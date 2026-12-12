import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../utils/app_log.dart';

const String _kLog = 'MigrateV105ToV106';

/// Brings storage written by 1.0.5 up to what 1.0.6 expects.
///
/// 1.0.6 searches a station by its stop id, and searches a kept trip again
/// from the stops in its `fromStopId` / `toStopId`. Up to 1.0.5 those held
/// the first and last stop the journey touched, which for a trip searched
/// from an address is the stop it boards at, not where it was searched
/// from. They now hold the stop the journey was searched from and to, null
/// for a point: what the planner put on the outermost places of the stored
/// snapshot, an id for a stop and none for a point ("START", "END").
class MigrateV105ToV106 {
  const MigrateV105ToV106._();

  /// The released version this migration reads storage from.
  static const String from = '1.0.5';

  /// The version whose storage it writes.
  static const String to = '1.0.6';

  /// Where 1.0.5 kept trips: JSON lists of trip objects, the saved ones
  /// and the recently opened ones. Literals, since they are facts about a
  /// released build.
  static const List<String> _tripLists = ['saved_trips', 'recent_trips'];

  /// Idempotent: the ids are read from the snapshot every time, so a
  /// second run writes what the first did. Storage it cannot read is left
  /// untouched, for the app to report as it does today.
  static Future<void> run(SharedPreferencesAsync prefs) async {
    for (final key in _tripLists) {
      await _migrateList(prefs, key);
    }
  }

  static Future<void> _migrateList(
    SharedPreferencesAsync prefs,
    String key,
  ) async {
    final raw = await prefs.getString(key);
    if (raw == null || raw.isEmpty) return;

    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException catch (e) {
      AppLog.warning(
        _kLog,
        '$key unreadable; left for the app to report',
        error: e,
      );
      return;
    }
    if (decoded is! List) return;

    var changed = 0;
    for (final entry in decoded) {
      if (entry is! Map<String, dynamic>) continue;
      final legs = switch (entry['itinerary']) {
        {'legs': final List<dynamic> legs} when legs.isNotEmpty => legs,
        _ => null,
      };
      if (legs == null) continue;
      final fromStop = _stopIdOf(legs.first, 'from');
      final toStop = _stopIdOf(legs.last, 'to');
      if (entry['fromStopId'] == fromStop && entry['toStopId'] == toStop) {
        continue;
      }
      _put(entry, 'fromStopId', fromStop);
      _put(entry, 'toStopId', toStop);
      changed++;
    }
    AppLog.info(
      _kLog,
      '$changed of ${decoded.length} trip(s) in $key given the stops '
      'they were searched by',
    );
    if (changed > 0) await prefs.setString(key, jsonEncode(decoded));
  }

  /// The stop id of [leg]'s [end] place, or null for a point.
  static String? _stopIdOf(Object? leg, String end) {
    if (leg is! Map) return null;
    return switch (leg[end]) {
      {'stopId': final String id} when id.isNotEmpty => id,
      _ => null,
    };
  }

  /// Stored as 1.0.5 wrote it: the key only when there is an id.
  static void _put(Map<String, dynamic> entry, String key, String? id) {
    if (id == null) {
      entry.remove(key);
    } else {
      entry[key] = id;
    }
  }
}
