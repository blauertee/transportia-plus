import '../models/saved_trip.dart';
import '../models/trip_group.dart';

/// What an edit did to the saved trips, as far as anything outside the list
/// cares: which trips have a different Plan A now (or are new), and which
/// trips are gone. The calendar holds one event per trip, for its Plan A.
class TripPlanChange {
  const TripPlanChange({required this.mainChanged, required this.removed});

  /// Trips (by group) whose Plan A is new or another connection than before.
  final Set<String> mainChanged;

  /// Trips (by group) that no longer exist.
  final Set<String> removed;

  bool get isEmpty => mainChanged.isEmpty && removed.isEmpty;
}

/// Edits to the plans of saved trips, on the stored list itself.
///
/// Every edit only moves connections in and out of groups; [normalize] then
/// gives out the letters by one rule, so no edit has to reason about them:
///
/// * a trip with one plan has no letter;
/// * a trip with plans always has a Plan A: the plan that was there first
///   when a second one joins, else (Plan A removed) the next in order;
/// * letters, once given, never move, except when "Make it Plan A" swaps two
///   or the rider puts the plans in another order ([orderPlans]);
/// * a new plan gets the first letter not in use.
///
/// Pure: the caller ([SavedTripsService]) runs these inside its storage
/// queue and tells the calendar what [TripPlanChange] says.
abstract final class TripPlanEdits {
  /// Runs [edit] on [trips], puts the letters right, and reports what
  /// changed.
  static TripPlanChange apply(
    List<SavedTrip> trips,
    void Function(List<SavedTrip> trips) edit,
  ) {
    final mainsBefore = _mains(trips);
    edit(trips);
    normalize(trips);
    final mainsAfter = _mains(trips);
    return TripPlanChange(
      mainChanged: {
        for (final MapEntry(:key, :value) in mainsAfter.entries)
          if (mainsBefore[key] != value) key,
      },
      removed: mainsBefore.keys.toSet().difference(mainsAfter.keys.toSet()),
    );
  }

  /// Saves [trip]: as a new trip, or as a plan of the trip [into].
  ///
  /// The same connection saved again keeps its place, letter and name when
  /// it stays where it was; saved into another trip, it moves there. A
  /// connection is only ever in one trip.
  static void add(List<SavedTrip> trips, SavedTrip trip, {String? into}) {
    final index = trips.indexWhere((t) => _isSame(t, trip));
    final existing = index == -1 ? null : trips.removeAt(index);
    final target = into != null && _groupExists(trips, into) ? into : null;

    if (target == null) {
      final stays = existing != null && into == null;
      final group = stays ? existing.group : _freshGroup(trips, trip.id);
      trips.add(
        trip
            .withLabel(existing?.label ?? trip.label)
            .asPlan(group: group, letter: stays ? existing.letter : null),
      );
      return;
    }

    final sameTrip = existing?.group == target;
    trips.add(
      trip
          .withLabel(_labelOf(trips, target))
          .asPlan(group: target, letter: sameTrip ? existing!.letter : null),
    );
  }

  /// Puts each of [replacements] in the place of the plan whose id is its
  /// key: the same trip, letter and name, another connection. What a plan
  /// is when a journey is joined on to it, or takes its place. A plan no
  /// longer saved is left out; a replacement already saved elsewhere moves
  /// here.
  static void replace(
    List<SavedTrip> trips,
    Map<String, SavedTrip> replacements,
  ) {
    for (final MapEntry(key: id, value: trip) in replacements.entries) {
      final index = trips.indexWhere((t) => t.id == id);
      if (index == -1) continue;
      final old = trips[index];
      final placed = trip
          .withLabel(old.label)
          .asPlan(group: old.group, letter: old.letter);
      trips[index] = placed;
      trips.removeWhere((t) => _isSame(t, trip) && !identical(t, placed));
    }
  }

  /// Whether [stored] is the connection [trip], under whichever of its ids.
  static bool _isSame(SavedTrip stored, SavedTrip trip) =>
      stored.isWholly(trip.id, trip.itinerary);

  /// Removes the connection [id]. Removing Plan A makes the next plan
  /// Plan A; the last plan left becomes a plain trip.
  static void remove(List<SavedTrip> trips, String id) {
    trips.removeWhere((t) => t.id == id);
  }

  /// Removes the whole trip [group], every plan of it.
  static void removeGroup(List<SavedTrip> trips, String group) {
    trips.removeWhere((t) => t.group == group);
  }

  /// Makes [id] its trip's Plan A, swapping letters with the plan that was.
  static void makeMain(List<SavedTrip> trips, String id) {
    final index = trips.indexWhere((t) => t.id == id);
    if (index == -1) return;
    final plan = trips[index];
    if (plan.isMainPlan) return;
    final mainIndex = trips.indexWhere(
      (t) => t.group == plan.group && t.letter == kMainPlanLetter,
    );
    trips[index] = plan.asPlan(group: plan.group, letter: kMainPlanLetter);
    if (mainIndex != -1) {
      final main = trips[mainIndex];
      trips[mainIndex] = main.asPlan(group: main.group, letter: plan.letter);
    }
  }

  /// Puts the plans of the trip [group] in the order of [ids], the first
  /// being Plan A. The letters in use stay the same, in order down the list.
  /// A plan not in [ids] (saved since they were read) goes on at the end.
  static void orderPlans(
    List<SavedTrip> trips,
    String group,
    List<String> ids,
  ) {
    final plans = trips.where((t) => t.group == group).toList()
      ..sort(TripGroup.compareLetters);
    final ordered = [
      for (final id in ids) ...plans.where((plan) => plan.id == id),
      ...plans.where((plan) => !ids.contains(plan.id)),
    ];
    for (final (i, plan) in ordered.indexed) {
      trips[trips.indexOf(plan)] = plan.asPlan(
        group: group,
        letter: plans[i].letter,
      );
    }
  }

  /// Keeps only [id] of its trip, which becomes a plain trip.
  static void keepOnly(List<SavedTrip> trips, String id) {
    final plan = trips.where((t) => t.id == id).firstOrNull;
    if (plan == null) return;
    trips.removeWhere((t) => t.group == plan.group && t.id != id);
  }

  /// Moves [id] into the trip [into], or out into a trip of its own when
  /// [into] is null.
  static void move(List<SavedTrip> trips, String id, {String? into}) {
    final plan = trips.where((t) => t.id == id).firstOrNull;
    if (plan == null || plan.group == into) return;
    trips.removeWhere((t) => t.id == id);
    if (into != null && _groupExists(trips, into)) {
      trips.add(
        plan.withLabel(_labelOf(trips, into)).asPlan(group: into, letter: null),
      );
      return;
    }
    trips.add(plan.asPlan(group: _freshGroup(trips, plan.id), letter: null));
  }

  /// Names the trip [id] belongs to; every plan carries the name.
  static void rename(List<SavedTrip> trips, String id, String? label) {
    final plan = trips.where((t) => t.id == id).firstOrNull;
    if (plan == null) return;
    for (var i = 0; i < trips.length; i++) {
      if (trips[i].group == plan.group) trips[i] = trips[i].withLabel(label);
    }
  }

  /// Gives out letters by the rule in the class comment, for every trip.
  static void normalize(List<SavedTrip> trips) {
    final byGroup = <String, List<int>>{};
    for (var i = 0; i < trips.length; i++) {
      byGroup.putIfAbsent(trips[i].group, () => []).add(i);
    }
    for (final members in byGroup.values) {
      if (members.length == 1) {
        final only = trips[members.single];
        if (only.letter != null) {
          trips[members.single] = only.asPlan(group: only.group, letter: null);
        }
        continue;
      }
      _letter(trips, members);
    }
  }

  static void _letter(List<SavedTrip> trips, List<int> members) {
    void set(int i, String letter) =>
        trips[i] = trips[i].asPlan(group: trips[i].group, letter: letter);

    final hasMain = members.any((i) => trips[i].letter == kMainPlanLetter);
    if (!hasMain) {
      // The plan that was there first is the one without a letter that
      // comes first; edits add new plans at the end. With none, Plan A was
      // removed, and the next in the rider's order takes its place.
      final unlettered = members.where((i) => trips[i].letter == null);
      final heir =
          unlettered.firstOrNull ??
          members.reduce(
            (a, b) => TripGroup.compareLetters(trips[b], trips[a]) < 0 ? b : a,
          );
      set(heir, kMainPlanLetter);
    }
    final used = {for (final i in members) ?trips[i].letter};
    for (final i in members) {
      if (trips[i].letter != null) continue;
      final letter = nextLetter(used);
      used.add(letter);
      set(i, letter);
    }
  }

  /// The first letter not in [used]: A to Z, then numbers.
  static String nextLetter(Set<String> used) {
    for (var code = 'A'.codeUnitAt(0); code <= 'Z'.codeUnitAt(0); code++) {
      final letter = String.fromCharCode(code);
      if (!used.contains(letter)) return letter;
    }
    var n = 27;
    while (used.contains('$n')) {
      n++;
    }
    return '$n';
  }

  static Map<String, String> _mains(List<SavedTrip> trips) => {
    for (final trip in trips)
      if (trip.isMainPlan) trip.group: trip.id,
  };

  static bool _groupExists(List<SavedTrip> trips, String group) =>
      trips.any((t) => t.group == group);

  static String? _labelOf(List<SavedTrip> trips, String group) =>
      trips.firstWhere((t) => t.group == group).label;

  /// A group for a trip of its own: its own id, unless a trip it left is
  /// still using that.
  static String _freshGroup(List<SavedTrip> trips, String id) {
    if (!_groupExists(trips, id)) return id;
    var n = 2;
    while (_groupExists(trips, '$id~$n')) {
      n++;
    }
    return '$id~$n';
  }
}
