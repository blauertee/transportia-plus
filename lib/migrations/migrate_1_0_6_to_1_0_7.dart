import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/saved_trip.dart';
import '../utils/app_log.dart';
import '../utils/ride_match.dart';

const String _kLog = 'MigrateV106ToV107';

/// Brings storage written by 1.0.6 up to what 1.0.7 expects.
///
/// 1.0.7 finds a saved plan by the id its own snapshot gives, and takes the
/// `parts` of a plan for journeys that plan rides. 1.0.6 wrote plans of
/// which neither holds:
///
/// * a plan taken further by a way of its own has an id ending where the
///   journey the rider picked ends, not where the plan does. The id its
///   snapshot gives is added to its `parts`, which hold every other id it
///   is known by; its own id stays, for the group and the calendar's
///   record, which are named after it;
/// * a plan branching off another at a change has all of that one's parts.
///   Those it doesn't ride are dropped, as far as the snapshots tell.
///
/// The ids of plans as they were before they were taken further were never
/// stored, and can't be recovered: the results those were saved from go on
/// showing as not saved.
///
/// Recent trips always had the id of their own snapshot, and no parts.
class MigrateV106ToV107 {
  const MigrateV106ToV107._();

  /// The released version this migration reads storage from.
  static const String from = '1.0.6';

  /// The version whose storage it writes.
  static const String to = '1.0.7';

  /// Where 1.0.6 kept saved trips, a JSON list of trip objects, and in one
  /// its other ids. Literals, since they are facts about a released build.
  static const String _savedTrips = 'saved_trips';
  static const String _parts = 'parts';

  /// Idempotent: an id already there is not added again, and what is
  /// dropped is gone. Storage and entries it cannot read are left untouched,
  /// for the app to report as it does today.
  static Future<void> run(SharedPreferencesAsync prefs) async {
    final raw = await prefs.getString(_savedTrips);
    if (raw == null || raw.isEmpty) return;

    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException catch (e) {
      AppLog.warning(
        _kLog,
        'Saved trips unreadable; left for the app to report',
        error: e,
      );
      return;
    }
    if (decoded is! List) return;

    // Read as the app reads them: the id to add is the one the app looks
    // the plan up by.
    final trips = [
      for (final entry in decoded)
        if (_read(entry) case final trip?)
          (entry: entry as Map<String, dynamic>, trip: trip),
    ];
    var changed = 0;
    for (final (:entry, :trip) in trips) {
      final ownId = SavedTrip.idOf(trip.itinerary);
      final parts = [
        for (final part in trip.parts)
          if (part == ownId ||
              !_isAnothers(part, trip, trips.map((t) => t.trip)))
            part,
        if (ownId != null && !trip.covers(ownId)) ownId,
      ];
      final isUnchanged =
          parts.length == trip.parts.length && parts.every(trip.parts.contains);
      if (isUnchanged) continue;
      if (parts.isEmpty) {
        entry.remove(_parts);
      } else {
        entry[_parts] = parts;
      }
      changed++;
    }
    AppLog.info(
      _kLog,
      '$changed of ${decoded.length} saved trip(s) given the ids they are '
      'known by',
    );
    if (changed > 0) await prefs.setString(_savedTrips, jsonEncode(decoded));
  }

  /// [entry] with its snapshot parsed, or null when it can't be read.
  static SavedTrip? _read(Object? entry) {
    if (entry is! Map<String, dynamic>) return null;
    try {
      return SavedTrip.fromJson(entry)..itinerary;
    } catch (e) {
      AppLog.warning(_kLog, 'A saved trip unreadable; left as it is', error: e);
      return null;
    }
  }

  /// Whether [part] is another plan's and not [trip]'s, for certain: one of
  /// [saved] rides it, and at those times [trip] rides something else.
  ///
  /// By the ids alone it could be [trip]'s all the same, from before its
  /// rides were renumbered; with no plan left that rides it, it stays.
  static bool _isAnothers(
    String part,
    SavedTrip trip,
    Iterable<SavedTrip> saved,
  ) {
    if (trip.ridesNamed(part) != null) return false;
    final rides = saved.map((other) => other.ridesNamed(part)).nonNulls;
    return rides.isNotEmpty &&
        rides.every(
          (legs) => whereTaken(ridesOf(trip.itinerary), legs) == null,
        );
  }
}
