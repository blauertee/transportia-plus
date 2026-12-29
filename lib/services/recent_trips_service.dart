import '../constants/prefs_keys.dart';
import '../models/itinerary.dart';
import '../models/saved_trip.dart';
import 'stored_list_store.dart';
import 'trip_end_addresses.dart';
import '../utils/app_log.dart';

/// The connections the rider most recently opened, kept as [SavedTrip]s.
///
/// A recent trip is a saved trip nobody asked to keep: the same snapshot of
/// a real departure, so reopening one shows that journey rather than
/// searching the same two places again. They live under their own key, so
/// the saved trips screen never lists them and saving one is still a
/// deliberate act.
///
/// Recorded when a result is opened, not when a search is run: a search
/// names two places, and the picker already offers recent places. What only
/// this list can give back is the connection itself.
class RecentTripsService {
  const RecentTripsService._();

  static final StoredListStore<SavedTrip> _store = StoredListStore(
    key: PrefsKeys.recentTrips,
    fromJson: SavedTrip.fromJson,
    toJson: (trip) => trip.toJson(),
  );

  /// How many are kept. The card lists every one of them, so this is also
  /// how long that list can get.
  static const int maxTrips = 5;

  /// Puts [itinerary] at the top, replacing the same connection if it was
  /// already there. Silently skips an itinerary the planner did not produce,
  /// which has no snapshot to keep.
  ///
  /// An end without a name gets its address once the trip is stored: opening
  /// a journey waits for nothing, and offline it is kept all the same.
  static Future<void> record(
    Itinerary itinerary, {
    String? fromName,
    String? toName,
    DateTime? now,
  }) async {
    final SavedTrip trip;
    try {
      trip = SavedTrip.fromItinerary(
        itinerary: itinerary,
        fromName: fromName,
        toName: toName,
        savedAt: now,
      );
    } on ArgumentError catch (e) {
      AppLog.warning('RecentTripsService', 'Not recorded: $e');
      return;
    }

    try {
      var stored = trip;
      await _store.update((trips) {
        final before = trips.where((t) => t.id == trip.id).firstOrNull;
        stored = _namedAs(before, trip);
        trips
          ..removeWhere((t) => t.id == trip.id)
          ..insert(0, stored);
        if (trips.length > maxTrips) trips.removeRange(maxTrips, trips.length);
        return true;
      });
      await _addAddresses(stored);
    } on StoredListUnreadable {
      // Remembered in passing; opening the trip matters more. The store
      // has logged it.
    }
  }

  /// [trip] with the names [before], the same connection opened earlier, has
  /// for ends [trip] has none for.
  static SavedTrip _namedAs(SavedTrip? before, SavedTrip trip) =>
      trip.withEndNames(
        from: trip.startIsNameless ? before?.fromName : null,
        to: trip.endIsNameless ? before?.toName : null,
      );

  static Future<void> _addAddresses(SavedTrip trip) async {
    if (!trip.startIsNameless && !trip.endIsNameless) return;
    final named = await withEndAddresses(trip);
    if (identical(named, trip)) return;
    await _store.update((trips) {
      // Gone if the list was cleared meanwhile.
      final index = trips.indexWhere((t) => t.id == trip.id);
      if (index < 0) return false;
      trips[index] = _namedAs(named, trips[index]);
      return true;
    });
  }

  /// Most recently opened first.
  static Future<List<SavedTrip>> getRecentTrips() async {
    return _store.read();
  }

  static Future<void> clearHistory() async {
    await _store.clear();
  }
}
