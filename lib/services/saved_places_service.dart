import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/prefs_keys.dart';
import '../models/saved_place.dart';
import '../models/transitous/enums.dart';
import '../utils/geo_utils.dart';
import '../utils/stored_list.dart';
import 'transitous_geocode_service.dart';
import '../utils/app_log.dart';

enum SavedPlacesBucket { search, timetable }

class SavedPlacesService {
  static const String _searchKey = PrefsKeys.savedPlacesSearch;
  static const String _timetableKey = PrefsKeys.savedPlacesTimetable;
  static const int maxPlaces = 50;
  static const int importanceStep = 3;
  static const int initialImportance = 15;

  static Future<List<SavedPlace>> loadPlaces({
    required SavedPlacesBucket bucket,
  }) async {
    final prefs = SharedPreferencesAsync();
    final raw = await prefs.getString(_keyFor(bucket));
    final places = _normalize(decodeStoredList(raw, SavedPlace.fromJson) ?? []);
    AppLog.debug(
      'SavedPlacesService',
      '${bucket.name}: ${places.length} place(s)',
    );
    return places;
  }

  static Future<void> savePlaces({
    required SavedPlacesBucket bucket,
    required List<SavedPlace> places,
  }) async {
    final prefs = SharedPreferencesAsync();
    final normalized = _normalize(places);
    final encoded = jsonEncode(
      normalized.map((place) => place.toJson()).toList(growable: false),
    );
    await prefs.setString(_keyFor(bucket), encoded);
    AppLog.debug(
      'SavedPlacesService',
      '${bucket.name}: saved ${normalized.length} place(s)',
    );
  }

  static List<SavedPlace> applySelection(
    List<SavedPlace> places,
    SavedPlace selected,
  ) {
    final updated = <SavedPlace>[];
    bool matched = false;

    for (final place in places) {
      final isPick = place.isPickOf(
        type: selected.type,
        name: selected.name,
        lat: selected.lat,
        lon: selected.lon,
      );
      if (isPick) {
        // More than one can be the pick when it was stored from several
        // sources: the first takes it, so it is listed once from here on.
        if (matched) continue;
        matched = true;
        updated.add(
          place.copyWith(
            name: selected.name,
            type: selected.type,
            lat: selected.lat,
            lon: selected.lon,
            importance: place.importance + importanceStep,
            // Backfills the id onto a place stored before it was recorded, so
            // re-picking a stop makes its timetable reachable again.
            stopId: selected.stopId ?? place.stopId,
            city: selected.city ?? place.city,
            countryCode: selected.countryCode ?? place.countryCode,
            // A pick from the recents list itself carries what was stored; a
            // geocoder answer can say nothing for a stop that has modes.
            modes: selected.modes.isNotEmpty ? selected.modes : place.modes,
            tz: selected.tz ?? place.tz,
          ),
        );
      } else {
        final nextImportance = place.importance - 1;
        if (nextImportance > 0) {
          updated.add(place.copyWith(importance: nextImportance));
        }
      }
    }

    if (!matched) {
      updated.add(selected.copyWith(importance: initialImportance));
    }

    return _normalize(updated);
  }

  /// Records that [suggestion] was picked, and returns the bucket's new
  /// contents.
  ///
  /// Reads the bucket as stored rather than taking a list from the caller: a
  /// copy kept by a screen goes stale as soon as another screen records a
  /// pick, and writing it back would drop that pick.
  ///
  /// Leaves the bucket as it is for a suggestion with no name, which is not
  /// worth remembering and would sort as an empty row.
  static Future<List<SavedPlace>> recordSelection({
    required SavedPlacesBucket bucket,
    required TransitousLocationSuggestion suggestion,
  }) {
    final name = suggestion.name.trim();
    if (name.isEmpty) return loadPlaces(bucket: bucket);
    final selected = SavedPlace(
      name: name,
      type: suggestion.type,
      lat: suggestion.lat,
      lon: suggestion.lon,
      importance: SavedPlace.defaultImportance,
      stopId: suggestion.stopId,
      city: suggestion.defaultArea,
      countryCode: suggestion.country,
      modes: suggestion.modes,
      tz: suggestion.tz,
    );
    return _update(bucket, (places) => applySelection(places, selected));
  }

  /// Records what serves the stop with [stopId], and its time zone, wherever it
  /// is remembered.
  ///
  /// A departure board says both of its stop, so opening one fills in a recent
  /// that was stored before they were, or picked from the recents
  /// list, which never asks the geocoder again. Nothing is written when no
  /// recent is that stop or it already says the same.
  static Future<void> recordStop({
    required SavedPlacesBucket bucket,
    required String stopId,
    required List<TransitMode> modes,
    required String? tz,
  }) async {
    if (modes.isEmpty && tz == null) return;
    await _fill(bucket, (place) {
      if (place.stopId != stopId) return null;
      final isKnown =
          (modes.isEmpty || listEquals(place.modes, modes)) &&
          (tz == null || place.tz == tz);
      if (isKnown) return null;
      return place.copyWith(modes: modes.isEmpty ? null : modes, tz: tz);
    });
  }

  /// Gives the recents at [lat], [lon] the time zone [tz], where they were
  /// stored without one: a journey found from there says it.
  static Future<void> recordZone(double lat, double lon, String tz) async {
    String keyOf(double lat, double lon) =>
        coordKey(lat, lon, decimals: SavedPlace.keyPrecision);
    final key = keyOf(lat, lon);
    for (final bucket in SavedPlacesBucket.values) {
      await _fill(
        bucket,
        (place) => place.tz == null && keyOf(place.lat, place.lon) == key
            ? place.copyWith(tz: tz)
            : null,
      );
    }
  }

  /// Puts what [filled] answers in the place of each of [bucket] it answers
  /// for; writes nothing where that is none.
  static Future<void> _fill(
    SavedPlacesBucket bucket,
    SavedPlace? Function(SavedPlace place) filled,
  ) => _update(bucket, (places) {
    final updated = [for (final place in places) filled(place)];
    if (updated.every((place) => place == null)) return null;
    return [for (final (i, place) in places.indexed) updated[i] ?? place];
  });

  /// The last change queued on the saved places, which the next one waits
  /// for, and the zone it was queued in.
  static Future<void> _lastUpdate = Future.value();
  static Zone? _lastUpdateZone;

  /// Reads [bucket], applies [change] and writes the result back, after every
  /// change queued before it has been written.
  ///
  /// Two changes that each read before the other wrote would otherwise keep
  /// only the later one. [change] answers null to leave the bucket alone.
  /// Returns the bucket as it now stands.
  static Future<List<SavedPlace>> _update(
    SavedPlacesBucket bucket,
    List<SavedPlace>? Function(List<SavedPlace> places) change,
  ) {
    // Waits only on a change from this zone. A widget test runs in a zone of
    // its own whose fake clock stops with it, so a change it left queued never
    // finishes, and the next test would wait on it for ever.
    final previous = identical(_lastUpdateZone, Zone.current)
        ? _lastUpdate
        : Future<void>.value();
    _lastUpdateZone = Zone.current;
    final result = previous.then((_) async {
      final places = await loadPlaces(bucket: bucket);
      final updated = change(places);
      if (updated == null) return places;
      await savePlaces(bucket: bucket, places: updated);
      return _normalize(updated);
    });
    _lastUpdate = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  static List<SavedPlace> _normalize(List<SavedPlace> places) {
    final filtered = [
      for (final place in places)
        if (place.importance > 0 && place.name.trim().isNotEmpty) place,
    ];
    filtered.sort((a, b) {
      final diff = b.importance.compareTo(a.importance);
      if (diff != 0) return diff;
      return a.name.compareTo(b.name);
    });
    if (filtered.length > maxPlaces) {
      filtered.removeRange(maxPlaces, filtered.length);
    }
    return filtered;
  }

  static String _keyFor(SavedPlacesBucket bucket) {
    return switch (bucket) {
      SavedPlacesBucket.search => _searchKey,
      SavedPlacesBucket.timetable => _timetableKey,
    };
  }
}
