import 'dart:convert';
import 'dart:developer' as developer;

import 'package:shared_preferences/shared_preferences.dart';

/// Brings storage written by 1.0.4 up to what 1.0.5 expects.
///
/// 1.0.5 keeps saved trips as groups of plans. Every trip saved before is a
/// trip of its own: a group of one, named after its own id, with no letter.
/// The calendar's record of the events it wrote is keyed by trip id, which
/// is that group, so it carries over as it is.
class MigrateV104ToV105 {
  const MigrateV104ToV105._();

  /// The released version this migration reads storage from.
  static const String from = '1.0.4';

  /// The version whose storage it writes.
  static const String to = '1.0.5';

  /// Where 1.0.4 kept saved trips: a JSON list of trip objects. A literal,
  /// since it is a fact about a released build.
  static const String _savedTrips = 'saved_trips';

  /// Idempotent: a trip that already has a group is left as it is. Storage
  /// it cannot read is left untouched, for the app to report as it does
  /// today rather than for a migration to overwrite.
  static Future<void> run(SharedPreferencesAsync prefs) async {
    final raw = await prefs.getString(_savedTrips);
    if (raw == null || raw.isEmpty) return;

    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException catch (e) {
      developer.log(
        'Saved trips unreadable; left for the app to report',
        name: 'MigrateV104ToV105',
        error: e,
      );
      return;
    }
    if (decoded is! List) return;

    var changed = false;
    for (final entry in decoded) {
      if (entry is! Map<String, dynamic>) continue;
      if (entry.containsKey('group')) continue;
      final id = entry['id'];
      if (id is! String) continue;
      entry['group'] = id;
      changed = true;
    }
    if (changed) await prefs.setString(_savedTrips, jsonEncode(decoded));
  }
}
