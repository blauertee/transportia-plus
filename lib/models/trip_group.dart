import '../utils/times_of_copies.dart';
import 'saved_trip.dart';

/// One saved trip as the rider sees it: its plans, Plan A first.
///
/// A trip saved on its own is a group of one. Built from the stored list on
/// every read rather than stored: the list of connections stays the one
/// thing on disk, and a group is only the connections sharing
/// [SavedTrip.group].
class TripGroup {
  TripGroup._(this.id, this.plans);

  /// [SavedTrip.group] of every plan in it.
  final String id;

  /// Plan A first, then B, C… by letter. A trip with no other plans holds
  /// just that one.
  final List<SavedTrip> plans;

  /// What the card shows first and the calendar holds.
  SavedTrip get main => plans.first;

  /// More than one plan: letters, a switcher and the rest apply.
  bool get hasPlans => plans.length > 1;

  /// The rider's name for the trip, the same on every plan.
  String? get label => main.label;

  /// What the trip is called within a sentence: "your trip to Leipzig Hbf", or
  /// by the name the rider gave it, "your trip “Leipzig day”".
  String get inWords => switch (label) {
    final name? => 'your trip “$name”',
    null => 'your trip to ${main.toName}',
  };

  /// When the last plan still to arrive gets in. A trip is over only once
  /// every plan is, since the rider may have taken any of them.
  DateTime get lastArrival => plans
      .map((plan) => plan.arrivalTime)
      .reduce((a, b) => a.isAfter(b) ? a : b);

  bool isPastAt(DateTime now) => lastArrival.isBefore(now);

  /// This trip for the rider to see: each plan with the live times another has of
  /// a train both take, where its own timetable has none. Worked out and never
  /// stored: see [withTimesOfCopies].
  late final TripGroup asItRuns = hasPlans
      ? TripGroup._(id, [for (final plan in plans) _asItRuns(plan)])
      : this;

  /// The plan here that [plan] is, as this trip has it: as stored for one of
  /// [asItRuns], and the other way round.
  SavedTrip? counterpartOf(SavedTrip plan) =>
      plans.where((own) => own.id == plan.id).firstOrNull;

  SavedTrip _asItRuns(SavedTrip plan) {
    final running = withTimesOfCopies(
      plan.itinerary,
      checkedAt: plan.liveUpdatedAt ?? plan.savedAt,
      others: [
        for (final other in plans)
          if (other.id != plan.id) checkedPlan(other),
      ],
    );
    return running.since == null
        ? plan
        : plan.withLiveItinerary(running.journey, at: null);
  }

  /// Groups [trips] by [SavedTrip.group], ordered by when their Plan A
  /// leaves; trips of one group keep the order of their letters.
  static List<TripGroup> fromTrips(Iterable<SavedTrip> trips) {
    final byGroup = <String, List<SavedTrip>>{};
    for (final trip in trips) {
      byGroup.putIfAbsent(trip.group, () => []).add(trip);
    }
    final groups = [
      for (final MapEntry(:key, :value) in byGroup.entries)
        TripGroup._(key, value..sort(compareLetters)),
    ];
    groups.sort((a, b) => a.main.departureTime.compareTo(b.main.departureTime));
    return groups;
  }

  /// A before B before … Z, and a plan without a letter (a trip on its own)
  /// first. Past Z letters run on as numbers, which sort by length first.
  static int compareLetters(SavedTrip a, SavedTrip b) {
    final x = a.letter;
    final y = b.letter;
    if (x == y) return 0;
    if (x == null) return -1;
    if (y == null) return 1;
    if (x.length != y.length) return x.length.compareTo(y.length);
    return x.compareTo(y);
  }
}
