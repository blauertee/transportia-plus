import 'dart:async';

import '../api/endpoints/trip_endpoint.dart';
import '../api/transitous_api_exception.dart';
import '../models/itinerary.dart';
import '../models/planner_place.dart';
import '../models/routing_options.dart';
import '../models/time_selection.dart';
import '../models/transitous/itinerary_id.dart';
import '../utils/journey_graph.dart';
import '../utils/trip_ways.dart';
import '../utils/via_stops.dart';
import 'rental_providers_service.dart';
import 'routing_options_service.dart';
import 'routing_service.dart';
import 'server_capabilities_service.dart';
import '../utils/app_log.dart';
import '../utils/log_caught.dart';

const String _kLog = 'JourneyGraph';

/// The search the results screen was opened with, which the journey graph
/// searches again with whatever has been locked.
class JourneyQuery {
  const JourneyQuery({
    required this.from,
    required this.to,
    required this.time,
    this.options,
  });

  final PlannerPlace from;
  final PlannerPlace to;
  final TimeSelection time;

  /// Null for the stored defaults.
  final RoutingOptions? options;

  /// This search from [from] instead.
  JourneyQuery startingAt(PlannerPlace from) =>
      JourneyQuery(from: from, to: to, time: time, options: options);
}

/// One search for the graph: [query] again, through its own via stops and
/// [via], and from where [lock] gets off when the journey is fixed up to a
/// ride.
class JourneyGraphSearch {
  const JourneyGraphSearch({
    required this.query,
    this.via = const [],
    this.along,
    this.lock,
    this.pageCursor,
    this.catchRide,
  });

  final JourneyQuery query;

  /// A ride to catch (#87): ways to it, rather than on from it as [lock]
  /// searches. Wins over [lock].
  final RideLock? catchRide;

  /// The locked stations. Which of them, and of the via stops of [query],
  /// are left to go through is for [viaStopsLeft] to say.
  final List<GraphStation> via;

  /// The journey the latest of [via] was locked on, for their order.
  final Itinerary? along;
  final RideLock? lock;

  /// The page before or after an earlier answer to the same search.
  final String? pageCursor;

  /// What this search has to go through, with [own] the via stops of
  /// [query]. Of a ride stayed on to [stayingTo], what the search on from
  /// there has to.
  OpenVias openVias(List<ViaStopOption> own, {TransitPlace? stayingTo}) {
    final target = catchRide;
    return viaStopsLeft(
      own: own,
      locked: via,
      along: along,
      kept: target?.ridesFrom ?? lock?.rides ?? const [],
      seam: target?.upTo.from ?? stayingTo ?? lock?.upTo.to,
    );
  }
}

/// A search through more via stops than the planner takes
/// ([JourneyGraphService.maxVia]), which it would refuse.
class TooManyViaStops implements Exception {
  const TooManyViaStops();

  @override
  String toString() => 'TooManyViaStops';
}

/// What one search found, with the cursors to the pages around it.
class JourneyGraphPage {
  const JourneyGraphPage(
    this.itineraries, {
    this.earlier,
    this.later,
    this.unchecked = 0,
    this.turnedDown = 0,
  });

  final List<Itinerary> itineraries;

  /// Journeys found and joined in the app that the planner gave no answer
  /// for (see [JourneyGraphService.planWhole]), and so are not among
  /// [itineraries]: none of them would have its change walks worked out.
  /// The same search again may find them.
  final int unchecked;

  /// Those the planner did answer for, but not with a journey to take: a
  /// change with no time for its walk, or other rides. The same search
  /// again leaves them out again.
  final int turnedDown;

  /// Null when there is no page that way. A search on from a locked ride
  /// has none earlier: those would leave before the ride gets in.
  final String? earlier;
  final String? later;
}

typedef JourneyGraphSearcher =
    Future<JourneyGraphPage> Function(JourneyGraphSearch search);

/// Asks the planner for [journey], put together in the app, by [id].
typedef JoinedJourneyFetcher =
    Future<Itinerary> Function(ItineraryId id, Itinerary journey);

/// Journeys joined in the app as the planner planned them, and how many
/// were left out ([JourneyGraphPage.unchecked],
/// [JourneyGraphPage.turnedDown]).
typedef PlannedJourneys = ({
  List<Itinerary> journeys,
  int unchecked,
  int turnedDown,
});

/// The searches behind the journey graph's locks.
///
/// A locked station is a via stop, beside those the rider searched with. A
/// locked ride fixes the journey up to where it gets off: the planner cannot
/// pin a ride inside a search, so the graph searches on from that station at
/// that time, through the via stops still ahead, and joins the results to
/// the fixed part.
class JourneyGraphService {
  const JourneyGraphService._();

  /// The planner takes no more via stops than this.
  static const int maxVia = 2;

  /// Time allowed between getting off the locked ride and boarding the next
  /// one; see [kChangeMargin].
  static const Duration changeMargin = kChangeMargin;

  static Future<JourneyGraphPage> search(JourneyGraphSearch search) async {
    final query = search.query;
    final base = query.options ?? await RoutingOptionsService.load();
    final open = search.openVias(base.via);
    if (open.stops.length > maxVia) throw const TooManyViaStops();
    final options = base.copyWith(via: open.stops);

    if (search.catchRide case final target?) {
      return _catch(query, target, options, stay: open.stay);
    }

    final lock = search.lock;
    if (lock == null) {
      final response = await RoutingService.findRoutesPaginated(
        from: query.from,
        to: query.to,
        timeSelection: query.time,
        options: options,
        pageCursor: search.pageCursor,
      );
      return JourneyGraphPage(
        response.itineraries,
        earlier: response.previousPageCursor,
        later: response.nextPageCursor,
      );
    }

    final getOff = lock.upTo.to;
    final response = await RoutingService.findRoutesPaginated(
      from: PlannerPlace.ofTransit(getOff),
      to: query.to,
      timeSelection: TimeSelection(
        dateTime: (getOff.arrival ?? lock.upTo.endTime).add(
          _atLeastMargin(open.stay),
        ),
        isArriveBy: false,
      ),
      options: options,
      pageCursor: search.pageCursor,
    );
    final joined = continueAfter(
      lock.itinerary,
      lock.upTo,
      response.itineraries,
    );
    final fetch = await joinedFetcher(options);
    final [changing, staying] = await Future.wait([
      planEach(joined, fetch: fetch),
      // Only with the first page: the pages after it go on from there.
      if (search.pageCursor == null)
        stayingOn(
          lock,
          trip: (tripId) async => (await TripEndpoint.trip(
            tripId: tripId,
            detailedLegs: false,
          )).legs.firstWhere((leg) => leg.isRide),
          plan: (from, at) async {
            final onward = search.openVias(base.via, stayingTo: from);
            if (onward.stops.length > maxVia) return const [];
            return (await RoutingService.findRoutesPaginated(
              from: PlannerPlace.ofTransit(from),
              to: query.to,
              timeSelection: TimeSelection(
                dateTime: at.add(onward.stay),
                isArriveBy: false,
              ),
              options: base.copyWith(via: onward.stops),
            )).itineraries;
          },
          fetch: fetch,
          hasViaLeft: open.stops.isNotEmpty,
        )
      else
        Future.value(_noJourneys),
    ]);
    return JourneyGraphPage(
      mergeOnward(changing.journeys, staying.journeys),
      later: response.nextPageCursor,
      unchecked: changing.unchecked + staying.unchecked,
      turnedDown: changing.turnedDown + staying.turnedDown,
    );
  }

  /// The time to leave between the rides kept and those searched for, where
  /// the rider wants to stay for [stay].
  static Duration _atLeastMargin(Duration stay) =>
      stay > changeMargin ? stay : changeMargin;

  static const PlannedJourneys _noJourneys = (
    journeys: [],
    unchecked: 0,
    turnedDown: 0,
  );

  /// Asks the planner for a joined journey under [options], the way
  /// [planWhole] needs it: every shape, and the way to the first ride and
  /// from the last looked for no further than it goes, by the shared vehicle
  /// it rents. Within all the server allows, by any vehicle, that search
  /// alone takes it past its own ten-second timeout.
  static Future<JoinedJourneyFetcher> joinedFetcher(
    RoutingOptions options,
  ) async {
    final rentalGroups = await RentalProvidersService.activeGroupIds();
    return (id, journey) => TripEndpoint.refreshItineraryById(
      id: id,
      options: options.toRefreshParams(
        itinerary: journey,
        everyShape: true,
        serverLimit:
            ServerCapabilitiesService.capabilities.value.maxPrePostTransitTime,
        rentalProviderGroups: rentalGroups,
      ),
    );
  }

  /// Ways to [target]'s ride, joined with it and the rest of its journey
  /// by [catchRide]: one search arriving at its boarding stop by the time
  /// it leaves less the change margin, or [stay] where that is longer. No
  /// pages: earlier ways to it would only wait longer, and later ones miss
  /// it.
  static Future<JourneyGraphPage> _catch(
    JourneyQuery query,
    RideLock target,
    RoutingOptions options, {
    required Duration stay,
  }) async {
    final ride = target.upTo;
    final board = ride.from;
    final waysTo = await RoutingService.findRoutesPaginated(
      from: query.from,
      to: PlannerPlace.ofTransit(board),
      timeSelection: TimeSelection(
        dateTime: (board.departure ?? ride.startTime).subtract(
          _atLeastMargin(stay),
        ),
        isArriveBy: true,
      ),
      options: options,
    );
    final caught = catchRide(
      journey: target.itinerary,
      ride: ride,
      waysTo: waysTo.itineraries,
      now: DateTime.now(),
      margin: changeMargin,
    );
    AppLog.info(
      _kLog,
      'Ways to catch: ${waysTo.itineraries.length} found, '
      '${caught.length} shown',
    );
    // Each asked of the planner whole, so the walk to the ride is worked
    // out and a way saved from here (a Plan B, say) has an id to share and
    // refresh it by, as a search's own have.
    final planned = await planEach(caught, fetch: await joinedFetcher(options));
    return JourneyGraphPage(
      planned.journeys,
      unchecked: planned.unchecked,
      turnedDown: planned.turnedDown,
    );
  }

  /// [lock]'s journey staying on the locked ride one stop further, and on
  /// from there: what the search from where it gets off cannot offer, since
  /// it starts once the ride has left. Planned as one journey each
  /// ([planEach]); none when there is no stop further or no search from
  /// it, which leaves the search from where it gets off to stand alone.
  ///
  /// A way that comes back to where [lock] gets off ([comesBackTo]) is left
  /// out: the rider could have waited there. Not when the journey still
  /// [hasViaLeft] to go through, which may be what it went there for.
  static Future<PlannedJourneys> stayingOn(
    RideLock lock, {
    required Future<Leg> Function(String tripId) trip,
    required Future<List<Itinerary>> Function(TransitPlace from, DateTime at)
    plan,
    required JoinedJourneyFetcher fetch,
    bool hasViaLeft = false,
  }) async {
    final tripId = lock.upTo.tripId;
    if (tripId == null || tripId.isEmpty) return _noJourneys;
    try {
      final service = await trip(tripId);
      final next = stopAfter(service, lock.upTo);
      final at = next?.timeAtTerminus;
      if (next == null || at == null) return _noJourneys;
      final found = await plan(next, at);
      return planEach([
        for (final continuation in found)
          if (stayOn(lock, service, next, continuation, margin: changeMargin)
              case (final joined, final ride))
            if (hasViaLeft ||
                !comesBackTo(
                  lock.upTo.to,
                  joined.legs.sublist(joined.legs.indexOf(ride) + 1),
                ))
              joined,
      ], fetch: fetch);
    } catch (e, stackTrace) {
      logCaught(e, stackTrace, name: _kLog, context: 'staying on the ride');
      return _noJourneys;
    }
  }

  /// The journeys changing where the locked ride gets off, and those
  /// staying on it, as one list by arrival; a journey both searches found
  /// is kept once.
  ///
  /// Staying on is only worth showing when it gets somewhere the change
  /// does not: a journey staying on that takes the same vehicles as one
  /// changing, and arrives no earlier, boards the next one a stop later
  /// for nothing, and is left out.
  static List<Itinerary> mergeOnward(
    List<Itinerary> changing,
    List<Itinerary> staying,
  ) {
    if (staying.isEmpty) return changing;
    final firstBy = <String, DateTime>{};
    for (final it in changing) {
      final vehicles = _vehiclesOf(it);
      final arrives = firstBy[vehicles];
      if (arrives == null || it.endTime.isBefore(arrives)) {
        firstBy[vehicles] = it.endTime;
      }
    }
    final onward = [...changing];
    for (final it in [
      ...staying,
    ]..sort((a, b) => a.endTime.compareTo(b.endTime))) {
      final vehicles = _vehiclesOf(it);
      final arrives = firstBy[vehicles];
      if (arrives != null && !it.endTime.isBefore(arrives)) continue;
      firstBy[vehicles] = it.endTime;
      onward.add(it);
    }
    return onward..sort((a, b) => a.endTime.compareTo(b.endTime));
  }

  /// The vehicles [journey] takes, in order, wherever it boards and leaves
  /// them: their trips, or the ride itself for one with none.
  static String _vehiclesOf(Itinerary journey) {
    final vehicles = <String>[];
    for (final leg in journey.legs) {
      if (!leg.isRide) continue;
      final trip = leg.tripId;
      final vehicle = trip == null || trip.isEmpty
          ? GraphRide.keyOf(leg)
          : trip;
      if (vehicles.isEmpty || vehicles.last != vehicle) vehicles.add(vehicle);
    }
    return vehicles.join(' ');
  }

  /// The planner's id to share [journey] by. Its own when it has one;
  /// otherwise, for a journey put together in the app (stitched, caught,
  /// joined, or saved while the planner was out of reach), the planner is
  /// asked for the whole by its legs ([plannerItineraryId]). A stopover is
  /// asked for as one walk past the place, which a link can't say. Null
  /// when the planner can't be reached or plans other rides.
  static Future<String?> shareableId(
    Itinerary journey, {
    JoinedJourneyFetcher? fetch,
  }) async {
    final own = journey.id;
    if (own != null && own.isNotEmpty) return own;
    final planned = (await _askWhole(journey, fetch)).journey;
    if (planned == null || !isSameJoinedJourney(journey, planned)) return null;
    final id = planned.id;
    return id == null || id.isEmpty ? null : id;
  }

  /// [journey] as the planner plans it whole ([takePlanned]): with an id to
  /// share and refresh it by, and every change walk worked out, which a
  /// journey joined in the app may have none of. [journey] itself when it
  /// has an id already.
  ///
  /// Or why not ([NotPlanned]): the planner can't be reached, plans other
  /// rides, or plans a change the rider can't make. Such a journey is not to
  /// be shown or kept, since there is no telling how the rider gets from one
  /// ride to the next.
  static Future<WholeJourney> planWhole(
    Itinerary journey, {
    JoinedJourneyFetcher? fetch,
  }) async {
    final own = journey.id;
    if (own != null && own.isNotEmpty) return (journey: journey, problem: null);
    final asked = await _askWhole(journey, fetch);
    final planned = asked.journey;
    final whole = planned == null ? asked : takePlanned(journey, planned);
    if (whole.problem case final problem?) {
      AppLog.info(_kLog, 'Joined journey left out: ${problem.name}');
    }
    return whole;
  }

  /// [way] of a trip as it is to be saved or shared: the plan it is, or one
  /// nobody saved as the planner plans it whole ([planWhole]), with an id.
  /// Asked for when the rider wants to keep it, not for every way shown.
  ///
  /// With the planner out of reach, the way as put together, with
  /// [NotPlanned.unreachable] beside it: unlike other journeys joined in the
  /// app it can be kept, since both halves were planned with the train they
  /// share and every walk is known. It gets its id from its next refresh, or
  /// when it is shared ([shareableId]). A way the planner turns down is not
  /// to be kept: no other app could open it.
  static Future<WholeJourney> wayToKeep(
    TripWay way, {
    JoinedJourneyFetcher? fetch,
  }) async {
    final journey = way.itinerary;
    if (way.isSaved) return (journey: journey, problem: null);
    final whole = await planWhole(journey, fetch: fetch);
    final planned = whole.journey?.plannedToLeave(journey.plannedStartTime);
    if (planned != null) return (journey: planned, problem: null);
    final keeps =
        whole.problem == NotPlanned.unreachable && !journey.hasBareChange;
    return keeps ? (journey: journey, problem: whole.problem) : whole;
  }

  /// Each of [journeys] as [planWhole] plans it, in order, leaving out
  /// those it can't.
  static Future<PlannedJourneys> planEach(
    List<Itinerary> journeys, {
    required JoinedJourneyFetcher fetch,
  }) async {
    final answers = await Future.wait([
      for (final journey in journeys) planWhole(journey, fetch: fetch),
    ]);
    final problems = [for (final answer in answers) ?answer.problem];
    final unchecked = problems.where((problem) => problem.canRetry).length;
    if (problems.isNotEmpty) {
      AppLog.info(
        _kLog,
        '${problems.length} of ${answers.length} joined journeys left out, '
        '$unchecked of them with no answer',
      );
    }
    return (
      journeys: [for (final answer in answers) ?answer.journey],
      unchecked: unchecked,
      turnedDown: problems.length - unchecked,
    );
  }

  /// The planner's answer for [journey] asked whole, as it comes.
  static Future<WholeJourney> _askWhole(
    Itinerary journey,
    JoinedJourneyFetcher? fetch,
  ) async {
    final id = plannerItineraryId(journey);
    // It rides nothing.
    if (id == null) return (journey: null, problem: NotPlanned.refused);
    try {
      final fetcher =
          fetch ?? await joinedFetcher(await RoutingOptionsService.load());
      return (journey: await fetcher(id, journey), problem: null);
    } catch (e, stackTrace) {
      logCaught(e, stackTrace, name: _kLog, context: 'planning it whole');
      return (
        journey: null,
        problem: _isRefusal(e) ? NotPlanned.refused : NotPlanned.unreachable,
      );
    }
  }

  static const int _kTimedOut = 408;
  static const int _kTooManyRequests = 429;

  /// Whether [error] is the server's answer to this very request, which
  /// asking again won't change, rather than trouble reaching it.
  static bool _isRefusal(Object error) {
    final status = error is TransitousApiException ? error.statusCode : null;
    if (status == null) return false;
    if (status == _kTimedOut || status == _kTooManyRequests) return false;
    return status >= 400 && status < 500;
  }
}
