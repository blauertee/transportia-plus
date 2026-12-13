import '../models/itinerary.dart';
import '../models/saved_trip.dart';
import '../models/time_selection.dart';
import '../utils/app_log.dart';
import '../utils/journey_graph.dart';
import '../utils/log_caught.dart';
import '../utils/trip_match.dart';
import 'journey_graph_service.dart';
import 'routing_options_service.dart';

const String _kLog = 'TripStitch';

/// Joins journeys on to saved plans, as one journey (#95): the graph's own
/// stitching of a locked ride and a search on from it, so the result is
/// planned as a whole and refreshes live like any other.
///
/// Nothing here stores anything: callers save what comes back, so they can
/// offer to undo it.
abstract final class TripStitchService {
  /// [candidate] and the plan of [stitch], as one connection to store in the
  /// plan's place ([PlanStitch.extendsPlan]) or as another plan of its trip.
  /// Null when the two can't be joined: one of them has no planner snapshot
  /// to store.
  static Future<SavedTrip?> join(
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
      return null;
    }
    final whole = upTo == null
        ? joined
        : await _plan(joined, upTo, fetch: fetch);
    final startsWithPlan =
        stitch.fit == PlanFit.after || stitch.fit == PlanFit.branchesOff;
    return _saved(
      whole,
      head: startsWithPlan ? plan : candidate,
      tail: startsWithPlan ? candidate : plan,
      label: plan.label,
      parts: [...plan.parts, candidate.id, ...candidate.parts],
    );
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
        parts: plan.parts,
      );
    }
    final fit = stitchWith(candidate, plan, allowReturn: true);
    final wanted = end == TripEnd.destination ? PlanFit.after : PlanFit.before;
    if (fit != null && fit.fit == wanted) {
      return join(candidate, fit, fetch: fetch);
    }
    try {
      final found = await _search(plan, candidate, end, search, fetch);
      if (found == null) return null;
      return _saved(
        found,
        head: destination ? plan : candidate,
        tail: destination ? candidate : plan,
        label: plan.label,
        parts: plan.parts,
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
              toLat: candidate.toLat,
              toLon: candidate.toLon,
            )
          : SavedTrip.fromItinerary(
              itinerary: added,
              fromName: candidate.fromName,
              fromLat: candidate.fromLat,
              fromLon: candidate.fromLon,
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
    // The default way to catch it comes first.
    final caught = page.itineraries.firstOrNull;
    if (caught == null) return null;
    final key = GraphRide.keyOf(first);
    final at = caught.legs.indexWhere(
      (leg) => leg.isRide && GraphRide.keyOf(leg) == key,
    );
    final before = at <= 0
        ? null
        : caught.legs.sublist(0, at).where((leg) => leg.isRide).lastOrNull;
    if (before == null) return caught;
    return _plan(caught, before, fetch: fetch);
  }

  /// [joined] as the planner plans it whole, joined after [upTo].
  static Future<Itinerary> _plan(
    Itinerary joined,
    Leg upTo, {
    JoinedJourneyFetcher? fetch,
  }) async {
    final fetcher =
        fetch ??
        await JourneyGraphService.joinedFetcher(
          await RoutingOptionsService.load(),
        );
    final [planned] = await JourneyGraphService.planJoined(
      [joined],
      upTo,
      fetch: fetcher,
    );
    return planned;
  }

  /// [journey] to store: from where [head] starts to where [tail] ends,
  /// named as they are.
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
        fromLat: head.fromLat,
        fromLon: head.fromLon,
        toName: tail.toName,
        toLat: tail.toLat,
        toLon: tail.toLon,
        label: label,
        parts: {...parts}.toList(),
      );
    } on ArgumentError catch (e) {
      AppLog.warning(_kLog, 'The joined journey cannot be saved: $e');
      return null;
    }
  }
}
