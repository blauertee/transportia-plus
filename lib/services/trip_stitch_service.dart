import '../models/itinerary.dart';
import '../models/saved_trip.dart';
import '../models/time_selection.dart';
import '../utils/app_log.dart';
import '../utils/geo_utils.dart';
import '../utils/journey_graph.dart';
import '../utils/log_caught.dart';
import '../utils/ride_match.dart';
import '../utils/trip_match.dart';
import 'journey_graph_service.dart';

const String _kLog = 'TripStitch';

/// Why two journeys could not be joined ([TripStitchService.join]).
enum JoinProblem {
  /// One of them has no planner snapshot to store.
  notStorable,

  /// The planner gave no answer for the whole; asking again may help.
  unreachable,

  /// The planner answered, and the change between them doesn't work.
  turnedDown,
}

/// The joined plan to store, or why there is none: one of the two is null.
typedef JoinedPlan = ({SavedTrip? trip, JoinProblem? problem});

/// Joins journeys on to saved plans, as one journey (#95): the graph's own
/// stitching of a locked ride and a search on from it, so the result is
/// planned as a whole and refreshes live like any other.
///
/// Nothing here stores anything: callers save what comes back, so they can
/// offer to undo it.
abstract final class TripStitchService {
  /// [candidate] and the plan of [stitch], as one connection to store in the
  /// plan's place ([PlanStitch.extendsPlan]) or as another plan of its trip.
  /// Joined at a change, it is the planner's journey for the whole, with
  /// the walk between worked out ([JourneyGraphService.planWhole]).
  ///
  /// Or why they can't be joined ([JoinProblem]). Nothing joined in the app
  /// goes without its change walk.
  static Future<JoinedPlan> join(
    SavedTrip candidate,
    PlanStitch stitch, {
    JoinedJourneyFetcher? fetch,
  }) async {
    final plan = stitch.plan;
    final journey = candidate.itinerary;
    final planned = plan.itinerary;
    final Itinerary? joined;
    final Leg? upTo;
    switch (stitch.fit) {
      case PlanFit.after:
        (journey: joined, :upTo) = appendJourney(
          planned,
          journey,
          placeName: plan.toName,
        );
      case PlanFit.before:
        (journey: joined, :upTo) = appendJourney(
          journey,
          planned,
          placeName: plan.fromName,
        );
      case PlanFit.branchesOff:
        final on = journey.legs.where((leg) => leg.isRide).firstOrNull;
        upTo = stitch.ride;
        joined = on == null || upTo == null
            ? null
            : joinAt(planned, upTo, journey, on);
      case PlanFit.joinsIn:
        final ride = stitch.ride;
        upTo = journey.legs.where((leg) => leg.isRide).lastOrNull;
        joined = ride == null || upTo == null
            ? null
            : joinAt(journey, upTo, planned, ride);
    }
    if (joined == null) {
      AppLog.warning(_kLog, 'Could not join at the ${stitch.fit.name} ride');
      return (trip: null, problem: JoinProblem.notStorable);
    }
    // A stopover keeps both journeys' own walks to and from the place.
    final (journey: whole, :problem) = upTo == null
        ? (journey: joined, problem: null)
        : await JourneyGraphService.planWhole(joined, fetch: fetch);
    if (whole == null) {
      AppLog.warning(
        _kLog,
        'Joined at the ${stitch.fit.name} ride, not planned: ${problem?.name}',
      );
      return (
        trip: null,
        problem: (problem?.canRetry ?? false)
            ? JoinProblem.unreachable
            : JoinProblem.turnedDown,
      );
    }
    final startsWithPlan =
        stitch.fit == PlanFit.after || stitch.fit == PlanFit.branchesOff;
    final trip = _saved(
      whole,
      head: startsWithPlan ? plan : candidate,
      tail: startsWithPlan ? candidate : plan,
      label: plan.label,
      parts: [
        ...stitch.extendsPlan ? _allOf(plan) : _partsIn(whole, plan),
        ..._allOf(candidate),
      ],
    );
    return (trip: trip, problem: trip == null ? JoinProblem.notStorable : null);
  }

  /// [plan] going on to where [candidate] goes ([TripEnd.destination]), or
  /// starting from where it starts ([TripEnd.start]): by [candidate] itself
  /// where it fits the plan, otherwise by the graph's own search, on from
  /// where the plan's last ride gets off or for ways to catch its first,
  /// taking the journey that gets in first or the default way to catch it.
  ///
  /// Null when nothing joins it there, and the plan stays as it is.
  static Future<SavedTrip?> extend(
    SavedTrip plan,
    SavedTrip candidate,
    TripEnd end, {
    JourneyGraphSearcher? search,
    JoinedJourneyFetcher? fetch,
  }) async {
    final destination = end == TripEnd.destination;
    if (takesFurther(plan, candidate, end)) {
      // Found in the Mesh with the plan locked: the plan and the way on
      // already, planned whole there.
      return _saved(
        candidate.itinerary,
        head: destination ? plan : candidate,
        tail: destination ? candidate : plan,
        label: plan.label,
        parts: _allOf(plan),
      );
    }
    final fit = stitchWith(candidate, plan, allowReturn: true);
    final wanted = end == TripEnd.destination ? PlanFit.after : PlanFit.before;
    if (fit != null && fit.fit == wanted) {
      return (await join(candidate, fit, fetch: fetch)).trip;
    }
    try {
      final found = await _search(plan, candidate, end, search, fetch);
      if (found == null) return null;
      return _saved(
        found,
        head: destination ? plan : candidate,
        tail: destination ? candidate : plan,
        label: plan.label,
        parts: _allOf(plan),
      );
    } catch (e, stackTrace) {
      logCaught(e, stackTrace, name: _kLog, context: 'extending a plan');
      return null;
    }
  }

  /// Whether [candidate] is [plan] taken further already: every ride of
  /// it, and more after ([TripEnd.destination]) or before, as the Mesh
  /// finds with the plan locked (see [heldIn]).
  static bool takesFurther(SavedTrip plan, SavedTrip candidate, TripEnd end) =>
      heldIn(
        candidate.itinerary,
        plan.itinerary,
        onward: end == TripEnd.destination,
      ) !=
      null;

  /// What [candidate] adds to [plan] where it takes it further (see
  /// [takesFurther]), as a journey of its own to join the trip's other
  /// plans to. Null where it does not take [plan] further, or stays on the
  /// plan's last ride past where it got off.
  static SavedTrip? addedTo(SavedTrip plan, SavedTrip candidate, TripEnd end) {
    final destination = end == TripEnd.destination;
    final added = heldIn(
      candidate.itinerary,
      plan.itinerary,
      onward: destination,
    )?.added;
    if (added == null) return null;
    try {
      return destination
          ? SavedTrip.fromItinerary(
              itinerary: added,
              fromName: plan.toName,
              toName: candidate.toName,
            )
          : SavedTrip.fromItinerary(
              itinerary: added,
              fromName: candidate.fromName,
              toName: plan.fromName,
            );
    } on ArgumentError catch (e) {
      AppLog.warning(_kLog, 'What the journey adds cannot be saved: $e');
      return null;
    }
  }

  static Future<Itinerary?> _search(
    SavedTrip plan,
    SavedTrip candidate,
    TripEnd end,
    JourneyGraphSearcher? search,
    JoinedJourneyFetcher? fetch,
  ) async {
    final rides = [
      for (final leg in plan.itinerary.legs)
        if (leg.isRide) leg,
    ];
    if (rides.isEmpty) return null;
    final searcher = search ?? JourneyGraphService.search;
    if (end == TripEnd.destination) {
      final page = await searcher(
        JourneyGraphSearch(
          query: JourneyQuery(
            from: plan.start,
            to: candidate.end,
            time: plan.timeSelection,
          ),
          lock: RideLock(plan.itinerary, rides.last),
        ),
      );
      if (page.itineraries.isEmpty) return null;
      return page.itineraries.reduce(
        (a, b) => b.endTime.isBefore(a.endTime) ? b : a,
      );
    }
    final first = rides.first;
    final page = await searcher(
      JourneyGraphSearch(
        query: JourneyQuery(
          from: candidate.start,
          to: plan.end,
          time: TimeSelection(dateTime: first.startTime, isArriveBy: true),
        ),
        catchRide: RideLock(plan.itinerary, first),
      ),
    );
    // The default way to catch it comes first. The plan's own way is among
    // them wherever the plan starts, and is no start from [candidate]'s.
    final caught = page.itineraries
        .where((way) => _startsWhere(way, candidate))
        .firstOrNull;
    if (caught == null) return null;
    return (await JourneyGraphService.planWhole(caught, fetch: fetch)).journey;
  }

  /// Whether [way] starts where [candidate] does.
  static bool _startsWhere(Itinerary way, SavedTrip candidate) {
    final start = way.legs.firstOrNull;
    if (start == null) return false;
    return coordinateDistanceInMeters(
          start.fromLat,
          start.fromLon,
          candidate.fromLat,
          candidate.fromLon,
        ) <=
        kSameEndMeters;
  }

  /// What a journey that takes all of [plan] covers: [plan] as it was, which
  /// the results it was saved from still show, and its parts.
  static List<String> _allOf(SavedTrip plan) => [plan.id, ...plan.parts];

  /// The parts of [plan] that [whole], branching off it or joining in, still
  /// takes. One that can't be found among the plan's rides is left out: its
  /// bookmark would remove a plan that may have nothing to do with it.
  static List<String> _partsIn(Itinerary whole, SavedTrip plan) => [
    for (final part in plan.parts)
      if (plan.ridesNamed(part) case final rides?)
        if (whereTaken(ridesOf(whole), rides) != null) part,
  ];

  /// [journey] to store, named from where [head] starts to where [tail] ends.
  ///
  /// It starts and ends where its own legs do: a way of its own to where
  /// [tail] goes may arrive at another platform or stop there, and by
  /// [tail]'s its id would not be the one it is looked up by
  /// ([SavedTrip.idOf]).
  static SavedTrip? _saved(
    Itinerary journey, {
    required SavedTrip head,
    required SavedTrip tail,
    required String? label,
    required List<String> parts,
  }) {
    try {
      return SavedTrip.fromItinerary(
        itinerary: journey,
        fromName: head.fromName,
        toName: tail.toName,
        label: label,
        parts: {...parts}.toList(),
      );
    } on ArgumentError catch (e) {
      AppLog.warning(_kLog, 'The joined journey cannot be saved: $e');
      return null;
    }
  }
}
