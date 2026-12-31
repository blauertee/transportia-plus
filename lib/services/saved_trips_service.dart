import 'package:flutter/foundation.dart';
import '../constants/prefs_keys.dart';
import '../models/itinerary.dart';
import '../models/routing_options.dart';
import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../utils/trip_plan_edits.dart';
import 'calendar_sync_service.dart';
import 'itinerary_refresh_service.dart';
import 'stored_list_store.dart';
import 'trip_end_addresses.dart';

import '../utils/app_log.dart';
import '../utils/log_caught.dart';

const String _kLog = 'SavedTripsService';

/// How long a save waits for the address of a place without a name. Then the
/// trip is saved under its coordinates.
const Duration _kAddressPatience = Duration(seconds: 2);

/// From how long before Plan A leaves a trip's plans are kept live: what is said
/// of them on the day is only as good as the last check.
const Duration kLiveFrom = Duration(hours: 3);

/// Told what happens to saved trips, a trip being a group of plans: when a
/// trip's Plan A is new or another connection, when a trip is renamed or
/// removed, and when the app clears old ones. Not told about live
/// refreshes, nor about plans other than A coming and going: the calendar
/// holds Plan A only.
abstract class SavedTripsListener {
  /// [main] is the Plan A of a trip that is new, or whose Plan A changed.
  void mainChanged(SavedTrip main);

  /// [main] is the Plan A of the trip that was renamed.
  void renamed(SavedTrip main);

  /// The trip [group] is gone, with all its plans.
  void removed(String group);

  /// The trips [groups] were cleared as long past.
  void pruned(List<String> groups);
}

/// Storage for connections the user chose to keep.
///
/// Unlike `RecentTripsService` there is no cap and nothing is evicted to
/// make room — a saved trip disappears only when the user removes it, or
/// once it is long enough in the past to be clutter. That is the whole
/// point of saving one.
class SavedTripsService {
  const SavedTripsService._();

  static final StoredListStore<SavedTrip> _store = StoredListStore(
    key: PrefsKeys.savedTrips,
    fromJson: SavedTrip.fromJson,
    toJson: (trip) => trip.toJson(),
  );

  /// How long a trip stays in the list after it has finished.
  static const Duration _keepPastTripsFor = Duration(days: 30);

  /// Keeps the calendar in step with the list. Replaced in tests.
  static SavedTripsListener listener = CalendarSyncService.listener;

  static final ValueNotifier<List<SavedTrip>> savedTripsListenable =
      ValueNotifier<List<SavedTrip>>(<SavedTrip>[]);

  /// Whether [savedTripsListenable] holds what is stored. Once it does,
  /// every change through this service keeps it so: nothing else writes
  /// the list while the app runs.
  static bool _loaded = false;

  /// The read [ensureLoaded] is waiting on, shared by every caller.
  static Future<void>? _loading;

  /// How many changes have been written, so a read that began before one
  /// does not put back what it replaced.
  static int _writes = 0;

  /// All saved trips, soonest departure first, read from storage.
  static Future<List<SavedTrip>> getSavedTrips() async {
    final writesBefore = _writes;
    final trips = await _readTrips();
    _loaded = true;
    if (_writes != writesBefore) {
      // A change landed during the read and is already shown; what was read
      // is older than it.
      return List.of(savedTripsListenable.value);
    }
    savedTripsListenable.value = List.unmodifiable(trips);
    return trips;
  }

  /// Fills [savedTripsListenable] from storage, unless it already holds what
  /// is stored. For what is built many times over, such as the save button
  /// on every card of a results list: each reading and decoding the whole
  /// list again would be wasted.
  static Future<void> ensureLoaded() {
    if (_loaded) return Future.value();
    return _loading ??= getSavedTrips().whenComplete(() => _loading = null);
  }

  /// Forgets that the list was read, so the next [ensureLoaded] reads
  /// storage as on a fresh start.
  @visibleForTesting
  static void forgetLoaded() {
    _loaded = false;
    _loading = null;
    savedTripsListenable.value = const [];
  }

  /// The saved trips as the rider sees them: each with its plans, soonest
  /// Plan A first.
  static List<TripGroup> groupsOf(List<SavedTrip> trips) =>
      TripGroup.fromTrips(trips);

  /// Saves [trip] as a trip of its own, or as a plan of the trip [into]
  /// (a [SavedTrip.group]). Saving a connection that is already saved keeps
  /// its name, and its letter where it stays; saved into another trip, it
  /// moves there.
  static Future<void> saveTrip(SavedTrip trip, {String? into}) async {
    final named = await _withAddresses(trip);
    await _edit(
      into == null ? 'Saved a trip' : 'Saved as a plan of a trip',
      (trips) => TripPlanEdits.add(trips, named, into: into),
    );
  }

  /// Puts each of [replacements] in the place of the plan whose id is its
  /// key, keeping its trip, letter and name: a plan with a journey joined
  /// on to it, or another journey the rider wants there instead.
  static Future<void> replacePlans(Map<String, SavedTrip> replacements) async {
    final named = Map.fromIterables(
      replacements.keys,
      await Future.wait(replacements.values.map(_withAddresses)),
    );
    await _edit(
      'Put a journey in the place of ${named.length} plan(s)',
      (trips) => TripPlanEdits.replace(trips, named),
    );
  }

  /// [trip] with addresses for its nameless ends. Looked up before the trip
  /// is stored, so that its calendar event has them too.
  static Future<SavedTrip> _withAddresses(SavedTrip trip) =>
      withEndAddresses(trip, patience: _kAddressPatience);

  /// Removes the connection [id]. A trip that loses its Plan A gets the next
  /// plan as Plan A; one left with a single plan is a plain trip.
  static Future<void> removeTrip(String id) => _edit(
    'Removed a trip or plan',
    (trips) => TripPlanEdits.remove(trips, id),
  );

  /// Removes the trip [group] with all its plans.
  static Future<void> removeGroup(String group) => _edit(
    'Removed a trip with its plans',
    (trips) => TripPlanEdits.removeGroup(trips, group),
  );

  /// Makes [id] its trip's Plan A; the plan that was A takes its letter.
  static Future<void> makeMain(String id) =>
      _edit('Made a plan Plan A', (trips) => TripPlanEdits.makeMain(trips, id));

  /// Puts the plans of the trip [group] in the order of [ids], the first
  /// being Plan A. The letters follow the order.
  static Future<void> orderPlans(String group, List<String> ids) => _edit(
    'Put plans in another order',
    (trips) => TripPlanEdits.orderPlans(trips, group, ids),
  );

  /// Keeps only [id] of its trip, removing the other plans.
  static Future<void> keepOnly(String id) => _edit(
    'Kept one plan of a trip',
    (trips) => TripPlanEdits.keepOnly(trips, id),
  );

  /// Moves [id] into the trip [into], or into a trip of its own.
  static Future<void> moveTrip(String id, {String? into}) => _edit(
    into == null
        ? 'Moved a plan to a trip of its own'
        : 'Moved a plan to another trip',
    (trips) => TripPlanEdits.move(trips, id, into: into),
  );

  /// Puts the trip [group] back exactly as [plans] were: what Undo does
  /// after an edit to it. Plans of other trips are left alone, so a live
  /// refresh stored meanwhile is kept.
  static Future<void> restoreGroup(String group, List<SavedTrip> plans) =>
      _edit('Put a trip back as it was, ${plans.length} plan(s)', (trips) {
        final ids = {for (final plan in plans) plan.id};
        trips.removeWhere((t) => t.group == group || ids.contains(t.id));
        trips.addAll(plans);
      });

  /// Sets a user-chosen name for the trip [id] belongs to. Pass null or
  /// blank to fall back to the generated label.
  static Future<void> renameTrip(String id, String? label) async {
    final trimmed = label?.trim();
    final name = trimmed == null || trimmed.isEmpty ? null : trimmed;
    SavedTrip? main;
    await _update((trips) {
      final plan = trips.where((t) => t.id == id).firstOrNull;
      if (plan == null) return false;
      TripPlanEdits.rename(trips, id, name);
      main = trips.firstWhere((t) => t.group == plan.group && t.isMainPlan);
      return true;
    });
    AppLog.info(_kLog, name == null ? 'Trip name cleared' : 'Trip renamed');
    if (main case final trip?) listener.renamed(trip);
  }

  /// Shows the plan [id] past [ride], which it breaks at, from now on; null
  /// folds what comes after that again.
  static Future<void> takeAnyway(String id, String? ride) => _update((trips) {
    final index = trips.indexWhere((t) => t.id == id);
    if (index == -1 || trips[index].takenAnyway == ride) return false;
    trips[index] = trips[index].takingAnyway(ride);
    return true;
  });

  /// Runs [edit] in the storage queue and tells the listener what it did to
  /// the trips' Plan A's.
  ///
  /// [what] says in the log what the edit was, never which trip.
  static Future<void> _edit(
    String what,
    void Function(List<SavedTrip> trips) edit,
  ) async {
    TripPlanChange? change;
    List<SavedTrip> after = const [];
    await _update((trips) {
      change = TripPlanEdits.apply(trips, edit);
      after = List.of(trips);
      return true;
    });
    final done = change;
    AppLog.info(
      _kLog,
      done == null
          ? '$what: nothing changed'
          : '$what: ${done.removed.length} trip(s) gone, '
                '${done.mainChanged.length} with a new Plan A',
    );
    if (done == null) return;
    for (final group in done.removed) {
      listener.removed(group);
    }
    for (final group in done.mainChanged) {
      final main = after.where((t) => t.group == group && t.isMainPlan);
      if (main.firstOrNull case final trip?) listener.mainChanged(trip);
    }
  }

  /// Whether a refresh result is worth storing over the saved snapshot.
  ///
  /// Only a check that actually reached live data, and only one that came
  /// back with *this* connection. A refresh reporting a changed connection is
  /// a different journey — overwriting with it would destroy the one the
  /// rider chose to keep, which is the whole point of saving it.
  static bool shouldStoreLiveResult({
    required bool didRefresh,
    required ItineraryFreshness freshness,
  }) => didRefresh && freshness != ItineraryFreshness.changed;

  /// Folds newly-refreshed real-time data into the stored trip, so reopening
  /// the app shows the times the operator last reported rather than the plan
  /// the trip was saved under.
  ///
  /// A no-op when the trip is not saved, or when [shouldStoreLiveResult] says
  /// this result has no business overwriting it. Rides the check found
  /// [renumbered] (old trip id to new) are stored either way: by the old
  /// ids they can't be looked up at all.
  static Future<void> storeLiveItinerary({
    required String id,
    required Itinerary refreshed,
    required bool didRefresh,
    required ItineraryFreshness freshness,
    Map<String, String> renumbered = const {},
    DateTime? at,
  }) async {
    final storesLive = shouldStoreLiveResult(
      didRefresh: didRefresh,
      freshness: freshness,
    );
    if (!storesLive && renumbered.isEmpty) return;

    // Read inside the queue, so a rename made while the check was out
    // lands first and is kept, rather than written over with what the trip
    // was called when the check began.
    try {
      await _update((trips) {
        final index = trips.indexWhere((t) => t.id == id);
        if (index == -1) return false;

        final stored = trips[index];
        final live = storesLive
            ? stored.withLiveItinerary(refreshed, at: at ?? DateTime.now())
            : stored;
        final updated = live.withRenumberedRides(renumbered);
        if (identical(updated, stored)) return false;

        trips[index] = updated;
        return true;
      });
    } on StoredListUnreadable {
      // Nobody asked for this write; the trip just stays as planned. The
      // store has logged it.
    }
  }

  /// Asks how [plan] runs now, for a screen that isn't on it, and keeps the
  /// answer as the plan's own screen does. A check that fails is logged, and
  /// leaves the times last stored and when that was.
  static Future<void> checkPlan(
    SavedTrip plan, {
    required RoutingOptions options,
    DateTime Function() now = DateTime.now,
  }) async {
    try {
      final result = await ItineraryRefreshService.refresh(
        plan.itinerary,
        options: options,
      );
      await storeLiveItinerary(
        id: plan.id,
        refreshed: result.itinerary,
        didRefresh: result.didRefresh,
        freshness: result.freshness,
        renumbered: result.renumbered,
        at: now(),
      );
    } catch (error, stack) {
      logCaught(error, stack, name: _kLog, context: 'live check of a plan');
    }
  }

  static Future<bool> isSaved(String id) async {
    final trips = await _readTrips();
    return trips.any((t) => t.id == id);
  }

  /// Drops trips whose last plan finished more than [_keepPastTripsFor]
  /// ago, all plans at once. Returns how many trips were removed.
  static Future<int> pruneExpired({DateTime? now}) async {
    final cutoff = (now ?? DateTime.now()).subtract(_keepPastTripsFor);
    var expired = <String>[];
    try {
      await _update((trips) {
        expired = [
          for (final group in TripGroup.fromTrips(trips))
            if (group.isPastAt(cutoff)) group.id,
        ];
        if (expired.isEmpty) return false;
        trips.removeWhere((t) => expired.contains(t.group));
        return true;
      });
    } on StoredListUnreadable {
      // Housekeeping; the screen that asked still has to open. The store
      // has logged it.
      return 0;
    }
    if (expired.isEmpty) return 0;
    AppLog.info(_kLog, 'Pruned ${expired.length} past trip(s)');
    listener.pruned(expired);
    return expired.length;
  }

  /// Clears up calendar events that are not a trip's one event. Run once
  /// each time the app starts; does nothing while the calendar setting is
  /// off, and never throws.
  static Future<void> tidyCalendar({DateTime? now}) => CalendarSyncService.tidy(
    readTrips: _store.readWhole,
    keepEndedBefore: (now ?? DateTime.now()).subtract(_keepPastTripsFor),
  );

  static Future<List<SavedTrip>> _readTrips() async {
    final trips = await _store.read();
    _sort(trips);
    return trips;
  }

  /// [change] applied in turn with every other change to the list, which is
  /// then kept sorted and shown.
  static Future<void> _update(
    bool Function(List<SavedTrip> trips) change,
  ) async {
    final written = await _store.update((trips) {
      if (!change(trips)) return false;
      _sort(trips);
      return true;
    });
    if (written != null) {
      _writes++;
      _loaded = true;
      savedTripsListenable.value = List.unmodifiable(written);
    }
  }

  static void _sort(List<SavedTrip> trips) {
    trips.sort((a, b) => a.departureTime.compareTo(b.departureTime));
  }
}
