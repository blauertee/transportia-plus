import 'dart:async';
import 'dart:math' as math;

import 'package:transportia/widgets/share_trip_sheet.dart';
import 'package:flutter/cupertino.dart' show CupertinoSliverRefreshControl;
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../theme/ui_icons.dart';
import '../models/results_view.dart';
import '../models/itinerary.dart';
import '../models/saved_journey.dart';
import '../models/saved_trip.dart';
import '../models/time_selection.dart';
import '../providers/theme_provider.dart';
import '../providers/trip_task.dart';
import '../models/routing_options.dart';
import '../models/routing_params.dart';
import '../services/journey_graph_service.dart';
import '../services/itinerary_refresh_service.dart';
import '../services/saved_trips_service.dart';
import '../models/trip_group.dart';
import '../widgets/journey/change_sheet.dart';
import '../widgets/journey/itinerary_head.dart';
import '../widgets/journey/pinned_head_sliver.dart';
import '../widgets/journey/journey_notice.dart';
import '../widgets/journey/line/journey_line_view.dart';
import '../widgets/journey/line/line_taps.dart';
import '../widgets/journey/ticket_fares.dart';
import '../utils/journey_line.dart';
import '../utils/line_branches.dart';
import '../utils/line_notices.dart';
import '../utils/one_train.dart';
import '../utils/plan_names.dart';
import '../utils/times_of_copies.dart';
import '../utils/trip_ways.dart';
import '../widgets/journey/legend/back_sheet.dart';
import '../widgets/journey/legend/signs_sheet.dart';
import '../widgets/journey/line/plan_sign.dart';
import '../widgets/journey/plan_tabs.dart';
import '../widgets/plan_actions_sheet.dart';
import '../utils/way_on.dart';
import '../utils/haptics.dart';
import '../services/routing_options_service.dart';
import '../services/transitous_geocode_service.dart';
import '../theme/app_colors.dart';
import '../navigation/routes.dart';
import '../utils/journey_graph.dart';
import '../utils/trip_match.dart' show TripEnd, shareEnd;
import '../utils/journey_progress.dart';
import '../utils/still_works.dart' show PlanBreak;
import '../utils/time_utils.dart';
import '../widgets/last_updated_footer.dart';
import '../widgets/save_trip_button.dart';
import '../widgets/save_trip_flow.dart';
import '../widgets/stop_departures_sheet.dart';
import 'connection_info_screen.dart';
import 'itinerary_list_screen.dart';
import 'itinerary_map_screen.dart';
import '../theme/app_text.dart';
import '../utils/app_log.dart';
import 'location_search_screen.dart';
import '../widgets/validation_toast.dart';
import '../widgets/extend_trip_dialog.dart' show WhichPlansDialog;
import '../services/saved_places_service.dart' show SavedPlacesBucket;
import '../services/location_service.dart';
import '../models/my_location.dart';
import '../models/route_field_kind.dart';
import '../utils/place_clock.dart';
import '../widgets/buttons/text_action.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;

/// How long the share sheet's link rows wait on the planner for an id
/// before they give up and offer the text alone.
const _kShareLinkTimeout = Duration(seconds: 5);

/// How often the "updated N ago" line and the progress fade are redrawn.
const Duration _kAgoTick = Duration(seconds: 30);

const String _kLog = 'ItineraryDetail';

/// How long before a trip leaves it still offers to plan getting to it:
/// any later, there is no time left to search, pick and make a way there.
const Duration _kGetHereLead = Duration(minutes: 10);

/// Under what stays on top, the place the screen opens at stands this far down:
/// enough to show that the journey comes from somewhere above.
const double _kOpenAtLead = 10;

/// What stays on top gets lower on the way down, so scrolling to a place takes
/// a few goes.
const int _kOpenAtTries = 4;

/// A trip of several plans, and which of them is on screen; null for a way
/// they make together that nobody has saved.
typedef _Trip = ({SavedTrip? plan, TripGroup group});

/// What a [_Drawn] was worked out from.
typedef _DrawnFrom = ({
  Itinerary journey,
  List<SavedTrip> plans,
  String? takenAnyway,
  int minute,
});

/// The line of a journey, the trip's other ways off it and the tabs of its
/// plans.
class _Drawn {
  const _Drawn(
    this._of, {
    required this.line,
    required this.branches,
    required this.tabs,
  });

  final _DrawnFrom _of;
  final JourneyLine line;
  final List<LineBranch> branches;
  final List<PlanTab> tabs;

  bool isOf(_DrawnFrom of) =>
      identical(_of.journey, of.journey) &&
      identical(_of.plans, of.plans) &&
      _of.takenAnyway == of.takenAnyway &&
      _of.minute == of.minute;
}

class ItineraryDetailScreen extends StatefulWidget with Screen<Never> {
  final Itinerary itinerary;

  /// Set when this screen is showing a stored connection rather than a
  /// result the user just searched for.
  ///
  /// A stored connection is stale by definition, so it is re-checked on
  /// open and the screen says what that check found.
  final SavedTrip? savedTrip;

  /// The places the user searched for, so saving from here names the trip
  /// the same way saving from the results list does.
  final String? fromName;
  final String? toName;

  /// What the trip's ends are called on its rows where the planner only has
  /// "START" or "END" and nothing above names them: My Location, which
  /// is not saved under that name (see [RoutingParams.fromName]).
  final String? fromLabel;
  final String? toLabel;

  /// Whether this was searched from My Location: the rider is already
  /// where it starts, so there is nowhere to plan getting there from.
  final bool fromMyLocation;

  /// What this was searched with, for a backup or its Mesh to search with
  /// too, through the same via stops. Null where nothing kept them, as for a
  /// saved trip: those then go by the rider's defaults.
  final RoutingOptions? options;

  /// The time the screen works out what still works and where the rider
  /// is by; the real clock when null. For tests and renders.
  final DateTime? now;

  /// The leg of [itinerary] to open scrolled to; null opens at the top, or once
  /// it is on its way where the clock is.
  final int? openAtLeg;

  /// How far down the screen that stands; right under what stays on top when
  /// null.
  final double? openAtTop;

  /// The trip whose plans [itinerary] is put together from, by its
  /// [TripGroup.id], when it is one of the ways they make that nobody has
  /// saved. Null for a plan, and for a journey of its own.
  final String? wayOf;

  /// [itinerary] itself, as the rider was given it or once opened it: a
  /// saved plan, a recent trip, a shared link. A result of a search or a
  /// trip's Mesh opens with [ItineraryDetailScreen.ofResult].
  const ItineraryDetailScreen({
    super.key,
    required this.itinerary,
    this.savedTrip,
    this.fromName,
    this.toName,
    this.fromLabel,
    this.toLabel,
    this.fromMyLocation = false,
    this.options,
    this.now,
    this.openAtLeg,
    this.openAtTop,
    this.wayOf,
  });

  /// What opening [itinerary] from results shows, whether they are listed or
  /// in the Mesh: where it is saved, the whole of the plan it is saved as,
  /// as opening that from the saved trips does. Where it is only a part of
  /// the plan, scrolled to that part.
  factory ItineraryDetailScreen.ofResult(
    Itinerary itinerary, {
    String? fromName,
    String? toName,
    String? fromLabel,
    String? toLabel,
    bool fromMyLocation = false,
    RoutingOptions? options,
  }) {
    final saved = SavedJourney.find(
      SavedTripsService.savedTripsListenable.value,
      SavedTrip.idOf(itinerary),
      itinerary,
    );
    if (saved == null) {
      return ItineraryDetailScreen(
        itinerary: itinerary,
        fromName: fromName,
        toName: toName,
        fromLabel: fromLabel,
        toLabel: toLabel,
        fromMyLocation: fromMyLocation,
        options: options,
      );
    }
    final startsThePlan = saved.isWhole || saved.firstLeg == 0;
    return ItineraryDetailScreen(
      itinerary: saved.plan.itinerary,
      savedTrip: saved.plan,
      fromMyLocation: fromMyLocation && startsThePlan,
      options: options,
      openAtLeg: startsThePlan ? null : saved.firstLeg,
    );
  }

  @override
  State<ItineraryDetailScreen> createState() => _ItineraryDetailScreenState();
}

class _ItineraryDetailScreenState extends State<ItineraryDetailScreen> {
  DateTime get _now => widget.now ?? DateTime.now();

  /// The journey as last checked, which is what gets stored.
  late Itinerary _checked;

  /// When [_checked]'s live times were asked for; null where nobody knows.
  DateTime? _checkedAt;

  /// The journey on screen: [_checked], with the live times another plan of its
  /// trip has of a train both take ([withTimesOfCopies]).
  Itinerary get _itinerary => _asItRuns.journey;

  /// When the oldest of the live times on screen were asked for.
  DateTime? get _lastUpdated {
    final (own, copies) = (_checkedAt, _asItRuns.since);
    return own != null && copies != null && copies.isBefore(own) ? copies : own;
  }

  ({Itinerary journey, DateTime? since}) get _asItRuns {
    final saved = SavedTripsService.savedTripsListenable.value;
    final of = (checked: _checked, at: _checkedAt, saved: saved);
    if (_running case final it?
        when identical(it.of.checked, of.checked) &&
            it.of.at == of.at &&
            identical(it.of.saved, of.saved)) {
      return it.running;
    }
    final running = withTimesOfCopies(
      _checked,
      checkedAt: _checkedAt ?? DateTime.now(),
      others: _otherPlans.map(checkedPlan),
    );
    _running = (of: of, running: running);
    return running;
  }

  ({
    ({Itinerary checked, DateTime? at, List<SavedTrip> saved}) of,
    ({Itinerary journey, DateTime? since}) running,
  })?
  _running;

  /// The plans of the trip on screen but the one it is.
  Iterable<SavedTrip> get _otherPlans {
    final trip = _trip;
    return trip == null
        ? const []
        : trip.group.plans.where((plan) => plan != trip.plan);
  }

  bool _isRefreshing = false;

  /// Legs behind the traveller when last logged, so the log says when the
  /// journey moves on rather than every tick.
  int? _loggedLegsPassed;
  Timer? _agoTicker;
  ItineraryFreshness? _freshness;

  final ScrollController _scroll = ScrollController();
  final GlobalKey _bar = GlobalKey();
  final GlobalKey _pinned = GlobalKey();
  final GlobalKey<JourneyLineViewState> _lineView = GlobalKey();

  /// The bar is scrolled away, and its buttons stand beside the strip.
  bool _isBarGone = false;

  /// Whether the fares under the price are showing.
  bool _ticketsOpen = false;

  /// The ride whose stops show, by [nameOfRide].
  String? _openRide;

  /// The last ride the journey broke at that the rider asked to see it past all
  /// the same, by [nameOfRide]. Kept with a saved plan
  /// ([SavedTrip.takenAnyway]).
  late String? _takenAnyway = widget.savedTrip?.takenAnyway;

  @override
  void initState() {
    super.initState();
    _checked = withOwnIds(widget.itinerary);
    _scroll.addListener(_followBar);
    _scrollToOpening(_kOpenAtTries);

    // What the screen opens on, before the check below answers. A search
    // result was fetched moments ago; a saved trip carries whatever the last
    // live check folded into it, so it opens on those times and says how old
    // they are rather than showing the plan and claiming to know nothing.
    // A way through a trip is made of plans that may each be older.
    _checkedAt = widget.savedTrip == null && widget.wayOf == null
        ? DateTime.now()
        : widget.savedTrip?.liveUpdatedAt;

    // Every open re-checks, not only a pull. Whether a change can still be
    // made is a claim about right now, and a screen that had been sat in
    // front of for twenty minutes was making it from whatever the list
    // screen had fetched. `_refreshRealTimeInfo` guards its own re-entry.
    unawaited(_refreshRealTimeInfo());

    _logProgress();
    _agoTicker = Timer.periodic(_kAgoTick, (_) {
      if (!mounted) return;
      _logProgress();
      setState(() {});
    });
  }

  @override
  void dispose() {
    _agoTicker?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _followBar() {
    final bar = _bar.currentContext?.size?.height;
    if (bar == null) return;
    // Pulled past the end of a page too short to hide it, it is still there.
    final position = _scroll.position;
    final isGone = math.min(position.pixels, position.maxScrollExtent) >= bar;
    if (isGone != _isBarGone) setState(() => _isBarGone = isGone);
  }

  /// Puts what the screen opens at where it is to stand: the leg it was opened
  /// for, else, on the way, the step before the one the clock is in.
  void _scrollToOpening(int tries) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final head = _pinned.currentContext?.findRenderObject() as RenderBox?;
      final view = _lineView.currentState;
      if (!mounted || head == null || view == null) return;
      final line = view.widget.line;
      final step = switch (widget.openAtLeg) {
        final leg? => line.placeOfLeg(leg),
        null => line.openingStep,
      };
      final top = step == null ? null : view.topOf(step);
      if (top == null) return;
      final wanted =
          widget.openAtTop ??
          head.localToGlobal(Offset(0, head.size.height)).dy + _kOpenAtLead;
      final position = _scroll.position;
      final to = position.pixels + top - wanted;
      final bar = _bar.currentContext?.size?.height ?? 0;
      // Never with the bar on top cut in two. Opened on the clock, or on a leg,
      // there is no reason to hide it for less than itself; standing where the
      // rider tapped, whichever is nearer.
      final showsBar = widget.openAtTop == null ? to < bar : to < bar / 2;
      final settled = showsBar ? 0.0 : math.max(to, bar);
      final end = position.maxScrollExtent;
      position.jumpTo(end < bar ? 0 : settled.clamp(0, end));
      // With its buttons the head is higher, and may reach over the step that
      // the bar was to be hidden for.
      if (showsBar && _isBarGone) return;
      if (tries > 1) _scrollToOpening(tries - 1);
    });
  }

  void _openStopSheet({
    required String? stopId,
    required String stopName,
    required DateTime referenceTime,
    required String? tz,
  }) => showStopDeparturesSheet(
    context,
    stopId: stopId,
    stopName: stopName,
    referenceTime: referenceTime,
    tz: tz,
  );

  /// Opens the journey map on one leg: walking, cycling and changing are the
  /// legs whose shape is the whole question, which side of the station, which
  /// exit, how far.
  void _showLegOnMap(Itinerary journey, int leg) {
    Haptics.lightTick();
    context.open(ItineraryMapScreen(itinerary: journey, initialLegIndex: leg));
  }

  /// What the day's live data last made of this plan, so the log says when
  /// that changes rather than on every build.
  String? _loggedDayState;

  void _logDayState(String state) {
    if (state == _loggedDayState) return;
    _loggedDayState = state;
    AppLog.info(_kLog, state);
  }

  /// Where the clock puts the traveller, at debug, when it changes.
  void _logProgress() {
    final progress = JourneyProgress(DateTime.now());
    final legs = _itinerary.legs;
    final passed = legs.where((leg) => progress.hasPassed(leg.endTime)).length;
    if (passed == _loggedLegsPassed) return;
    _loggedLegsPassed = passed;
    AppLog.debug(_kLog, 'Journey progress: $passed of ${legs.length} leg(s)');
  }

  Future<void> _refreshRealTimeInfo() async {
    if (ItineraryRefreshService.isLongPast(_itinerary, now: _now)) {
      AppLog.debug(_kLog, 'No live check: the journey is long past');
      return;
    }
    if (_isRefreshing) {
      AppLog.debug(_kLog, 'Live check already running');
      return;
    }
    AppLog.debug(
      _kLog,
      'Live check${widget.savedTrip == null ? '' : ' of a saved trip'}',
    );

    _isRefreshing = true;
    try {
      // The refresh re-plans, so it needs the settings the journey was planned
      // under; without them the server answers with its own defaults and the
      // street legs come back unrouted.
      final options = await RoutingOptionsService.load();
      final result = await ItineraryRefreshService.refresh(
        _checked,
        options: options,
      );

      if (!mounted) return;

      // Only move the timestamp when live data actually arrived, so a pull
      // that reached nothing does not read as a successful refresh.
      final now = DateTime.now();
      setState(() {
        _freshness = result.freshness;
        if (result.didRefresh) {
          _checked = result.itinerary;
          _checkedAt = now;
        }
      });

      // Keep what the check found, so a restart opens on it instead of on the
      // plan. The service decides whether this result may overwrite the stored
      // connection — a refresh that came back with a different one may not.
      final saved = widget.savedTrip;
      if (saved != null) {
        unawaited(
          SavedTripsService.storeLiveItinerary(
            id: saved.id,
            refreshed: result.itinerary,
            didRefresh: result.didRefresh,
            freshness: result.freshness,
            renumbered: result.renumbered,
            at: now,
          ),
        );
      }
      if (result.freshness != ItineraryFreshness.unreachable) {
        await _checkCopies(options);
      }
    } finally {
      // Cleared however the check ended: loading the options or the
      // refresh itself may throw, and left set, nothing would refresh
      // again until the screen closed.
      _isRefreshing = false;
    }
  }

  /// Checks the other plans that may have live times of a train this journey has
  /// none of, as Saved trips checks them, and only where it hasn't just done so:
  /// see [plansToAsk]. What they say then is on screen as soon as it is stored.
  Future<void> _checkCopies(RoutingOptions options) async {
    if (!_checked.startTime.isBefore(_now.add(kLiveFrom))) return;
    final plans = plansToAsk(_checked, _otherPlans, checkedAt: DateTime.now());
    for (final plan in plans) {
      if (!mounted) return;
      if (ItineraryRefreshService.isLongPast(plan.itinerary, now: _now)) {
        continue;
      }
      AppLog.debug(
        _kLog,
        'Live check of Plan ${plan.letter} for a train of it',
      );
      await SavedTripsService.checkPlan(plan, options: options);
    }
  }

  /// Re-plans the same journey, so the user has somewhere to go when the
  /// stored connection no longer works.
  void _findAlternatives(SavedTrip trip, {required DateTime departAt}) {
    AppLog.info(_kLog, 'Searching the saved trip again');
    unawaited(
      ItineraryListScreen.searchAgain(
        context,
        trip,
        time: TimeSelection(dateTime: departAt, isArriveBy: false),
      ),
    );
  }

  /// Opens the journey graph with this journey fixed up to [ride], searching
  /// on from where it gets off: how to replace a change that will not work,
  /// or see what else there is from there.
  ///
  /// For a part of a saved plan, the plan is what is fixed up to [ride], and
  /// searched to where it ends: saved, what is found is another plan of the
  /// trip, which a way along that part alone would not be.
  ///
  /// [along] is the journey [ride] is one of, where another plan carries on.
  void _openGraphUpTo(Leg ride, {Itinerary? along}) {
    AppLog.info(_kLog, 'Looking for backups from a change');
    Haptics.lightTick();
    final saved = _savedAs;
    final plan = saved != null && _isPartWith(saved, ride) ? saved.plan : null;
    final journey = plan?.itinerary ?? along ?? _itinerary;
    final legs = journey.legs;
    final origin = legs.first.from;
    final destination = legs.last.to;
    // The names searched for where there were any: the planner calls plain
    // coordinates "START" and "END".
    final from = _suggestionFor(
      origin,
      'graph-from',
      name: plan?.fromName ?? widget.fromName ?? widget.savedTrip?.fromName,
    );
    final to = _suggestionFor(
      destination,
      'graph-to',
      name: plan?.toName ?? widget.toName ?? widget.savedTrip?.toName,
    );
    context.start(
      plan == null ? _backupTask() : AddPlan.to(plan.group),
      ItineraryListScreen(
        params: RoutingParams(
          from: from,
          to: to,
          time: TimeSelection(dateTime: journey.startTime, isArriveBy: false),
          options: widget.options,
        ),
        initialView: ResultsView.graph,
        lockedUpTo: RideLock(journey, ride),
      ),
    );
  }

  /// Whether this journey is only a part of the plan [saved] says, and that
  /// plan takes [ride].
  static bool _isPartWith(SavedJourney saved, Leg ride) =>
      !saved.isWhole && RideLock(saved.plan.itinerary, ride).rides.isNotEmpty;

  /// This journey's trip in the Mesh, with what a save from there means:
  /// another plan of it. Null for a journey that can't be saved.
  ({TripTask task, ItineraryListScreen screen})? _meshTask() {
    if (_savedAs?.group ?? _trip?.group case final group?) {
      return (
        task: AddPlan.to(group.id),
        screen: ItineraryListScreen.plansOf(
          group,
          opening: _savedAs?.plan,
          options: widget.options,
        ),
      );
    }
    final journey = _asTrip();
    if (journey == null) return null;
    return (
      task: AddPlan.asBackupFor(journey),
      screen: ItineraryListScreen.journey(journey, options: widget.options),
    );
  }

  void _openMesh() {
    final mesh = _meshTask();
    if (mesh == null) return;
    AppLog.info(_kLog, 'Trip Mesh View from the detail');
    Haptics.lightTick();
    unawaited(context.start(mesh.task, mesh.screen));
  }

  /// Saves from a search for a backup go into this journey's trip; for a
  /// journey not saved yet, the first save keeps it as Plan A.
  TripTask _backupTask() {
    if (_savedAs case final saved? when saved.isWhole) {
      return AddPlan.to(saved.plan.group);
    }
    if (_trip case final trip?) return AddPlan.to(trip.group.id);
    try {
      return AddPlan.asBackupFor(
        SavedTrip.fromItinerary(
          itinerary: _itinerary,
          fromName: widget.fromName,
          toName: widget.toName,
        ),
      );
    } on ArgumentError {
      return PlanTrip();
    }
  }

  /// This journey as a trip to join another on to: as saved, or as it
  /// would be saved. Null for one that can't be saved.
  SavedTrip? _asTrip() {
    if (_savedAs case final saved? when saved.isWhole) return saved.plan;
    try {
      return SavedTrip.fromItinerary(
        itinerary: _itinerary,
        fromName: widget.fromName,
        toName: widget.toName,
      );
    } on ArgumentError {
      return null;
    }
  }

  /// Whether the trip can be made longer: it is one that can be saved. A way its
  /// plans make together has to be saved first, or it would go on as another
  /// trip.
  bool get _canExtend {
    if (_savedId == null || _itinerary.legs.isEmpty) return false;
    final trip = _trip;
    return trip == null || trip.plan != null;
  }

  /// Somewhere to come from is planned only while there is time to get
  /// there ([_kGetHereLead]), and not from where the rider already is
  /// ([ItineraryDetailScreen.fromMyLocation]); and somewhere to go on to only before it gets
  /// in: a save joins on only to
  /// a trip not yet over. And only from a station: a trip ending at a place
  /// of its own can't go on as one journey MOTIS takes yet (see
  /// [meetsAtStation]).
  bool get _canExtendStart =>
      _canExtend &&
      !widget.fromMyLocation &&
      _now.isBefore(_itinerary.startTime.subtract(_kGetHereLead)) &&
      startsAtStation(_itinerary);
  bool get _canExtendDestination =>
      _canExtend &&
      _now.isBefore(_itinerary.endTime) &&
      endsAtStation(_itinerary);

  /// When a journey joined on at [end] has to get in by (the start), or
  /// may leave from (the end). A trip ending on a ride leaves a change's
  /// worth of time to make the next one; one ending with a walk already
  /// has it.
  DateTime _extensionTime(TripEnd end) {
    final legs = _itinerary.legs;
    final onward = end == TripEnd.destination;
    final margin = (onward ? legs.last : legs.first).isRide
        ? kChangeMargin
        : Duration.zero;
    return onward
        ? _itinerary.endTime.add(margin)
        : _itinerary.startTime.subtract(margin);
  }

  /// Asks where this trip goes on to ([TripEnd.destination]), or where it
  /// starts from, then shows the ways between there and this trip's end in
  /// the Mesh, with the trip in them, locked: on from its last ride, or to
  /// its first. The one picked is saved as the trip taken further (#95,
  /// #126). Back steps out one screen at a time, to here; a save comes
  /// back here, showing the trip as it now is.
  ///
  /// Which plans go along is asked now, if at all, not on saving.
  Future<void> _extendTrip(TripEnd end) async {
    final trip = _asTrip();
    if (trip == null) return;
    AppLog.info(_kLog, 'Adding to the trip: ${end.name}');
    Haptics.lightTick();
    final everyPlan = await _extendsEveryPlan(end);
    if (everyPlan == null || !mounted) return;
    final legs = _itinerary.legs;
    final onward = end == TripEnd.destination;
    final rides = [
      for (final leg in legs)
        if (leg.isRide) leg,
    ];
    if (rides.isEmpty) return;
    final fixed = RideLock(_itinerary, onward ? rides.last : rides.first);
    final TransitousLocationSuggestion here = onward
        ? _suggestionFor(legs.last.to, 'extend-from', name: trip.toName)
        : _suggestionFor(legs.first.from, 'extend-to', name: trip.fromName);
    final time = TimeSelection(
      dateTime: _extensionTime(end),
      isArriveBy: !onward,
    );
    // The rider's defaults, not whatever the routing screen last held: that
    // was another search.
    final options = await RoutingOptionsService.load();
    if (!mounted) return;
    final search = LocationSearchScreen(
      title: onward ? 'Destination' : 'Origin',
      bucket: SavedPlacesBucket.search,
      placeBias: LatLng(here.lat, here.lon),
      showMyLocation: true,
    );
    final joined = await context.start(
      ExtendTrip(trip, end, everyPlan: everyPlan),
      search.followedBy((place) async {
        if (place.isMyLocation && !await LocationService.ensurePermission()) {
          if (mounted) {
            showValidationToast(
              context,
              'Location permission required to use My Location',
            );
          }
          return null;
        }
        return ItineraryListScreen(
          params: RoutingParams(
            from: onward ? here : place,
            to: onward ? place : here,
            time: time,
            options: options,
          ),
          initialView: ResultsView.graph,
          lockedUpTo: onward ? fixed : null,
          catching: onward ? null : fixed,
          fixedEnd: onward ? RouteFieldKind.from : RouteFieldKind.to,
        );
      }),
    );
    if (joined == null || !mounted) return;
    AppLog.info(_kLog, 'Showing the trip it was joined on to');
    _showInstead(joined);
  }

  /// Whether every plan of this one's trip goes on (or starts earlier)
  /// with it: asked only when they end (or start) at different stations, where
  /// one place may suit some plans and not others. Null when the rider
  /// cancels.
  Future<bool?> _extendsEveryPlan(TripEnd end) async {
    final trip = _trip;
    final plan = trip?.plan;
    if (trip == null || plan == null) return false;
    if (shareEnd(trip.group.plans, end)) return true;
    final every = await context.open(
      WhichPlansDialog(group: trip.group, plan: plan, end: end),
    );
    AppLog.info(
      _kLog,
      'Plans to take further: '
      '${switch (every) {
        null => 'cancelled',
        true => 'every plan',
        false => 'this one',
      }}',
    );
    return every;
  }

  /// A place from the itinerary, in the shape the route fields take.
  ///
  /// The stop's own id where it has one, so the field reads as a station
  /// rather than a pair of coordinates.
  TransitousLocationSuggestion _suggestionFor(
    TransitPlace place,
    String tag, {
    String? name,
  }) => TransitousLocationSuggestion(
    id: place.stopId ?? '$tag-${place.lat},${place.lon}',
    stopId: place.stopId,
    name: name ?? place.name,
    lat: place.lat,
    lon: place.lon,
    tz: place.tz,
    type: place.isStop ? 'STOP' : 'PLACE',
  );

  /// The next time today or tomorrow that this trip's departure comes
  /// round, for repeating a journey already taken.
  DateTime _nextOccurrence(DateTime departure, {required String? tz}) {
    final clock = clockAt(departure, tz: tz);
    final now = DateTime.now();
    final today = dayAt(now, tz: tz);
    DateTime on(DateTime day) =>
        momentOf(day, hour: clock.hour, minute: clock.minute, tz: tz);
    final next = on(today);
    return next.isAfter(now) ? next : on(today.add(const Duration(days: 1)));
  }

  /// Whether the times on screen are the timetable's, as far as the last
  /// check can tell: it learned nothing live, and the trip carries no live
  /// times from before either. A saved trip reopened offline shows the live
  /// times it stored, and must not be labelled scheduled above them.
  bool get _showsPlannedTimes => switch (_freshness) {
    ItineraryFreshness.scheduled ||
    ItineraryFreshness.unreachable => !_itinerary.hasLiveTimes,
    _ => false,
  };

  /// The one thing worth saying about a saved trip's current state, or null
  /// when it is simply live and on time.
  ///
  /// Where it breaks, [isDrawn], the line says so.
  Widget? _savedTripNotice(TripGroup? group, {required bool isDrawn}) {
    final trip = widget.savedTrip;
    if (trip == null) return null;

    // Over once every plan is: a rider who switched to a later plan is
    // still travelling after this one gets in.
    if (group?.isPastAt(_now) ?? trip.isPastAt(_now)) {
      return JourneyNotice(
        icon: UiIcons.history,
        message: 'This trip has already happened.',
        actionLabel: 'Search again',
        onAction: () => _findAlternatives(
          trip,
          departAt: _nextOccurrence(trip.departureTime, tz: trip.departureTz),
        ),
      );
    }

    if (_freshness == ItineraryFreshness.changed && !isDrawn) {
      return JourneyNotice(
        icon: UiIcons.warning,
        message: 'This connection has changed.',
        actionLabel: 'Find alternatives',
        tint: AppColors.disrupted,
        onAction: () => _findAlternatives(trip, departAt: trip.departureTime),
      );
    }

    return null;
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    // The trip's plans come and go from other screens too.
    return ListenableBuilder(
      listenable: SavedTripsService.savedTripsListenable,
      builder: (context, _) => _buildScreen(context),
    );
  }

  /// The id this connection is (or would be) saved under. Kept from the
  /// start: a refresh moves the times, not the connection.
  late final String? _savedId =
      widget.savedTrip?.id ?? SavedTrip.idOf(widget.itinerary);

  /// How this connection is saved now: other screens save and remove too.
  SavedJourney? get _savedAs => SavedJourney.find(
    SavedTripsService.savedTripsListenable.value,
    _savedId,
    widget.itinerary,
  );

  /// This connection's trip, when it is saved as a plan of one with others, or
  /// put together from its plans without being one ([plan] is then null).
  /// Not for a part of a plan: it has none of its own to switch between.
  _Trip? get _trip {
    if (_savedAs case final saved? when saved.isWhole) {
      return saved.group.hasPlans
          ? (plan: saved.plan, group: saved.group)
          : null;
    }
    final group = _groupOf(widget.wayOf);
    return group == null || !group.hasPlans ? null : (plan: null, group: group);
  }

  static TripGroup? _groupOf(String? id) => id == null
      ? null
      : TripGroup.fromTrips(
          SavedTripsService.savedTripsListenable.value,
        ).where((group) => group.id == id).firstOrNull;

  /// Every way through [trip], the one on screen as it runs now.
  TripWays _waysOf(_Trip trip) => TripWays(
    trip.group.plans,
    open: _itinerary,
    openAs: trip.plan,
    openCheckedAt: _lastUpdated,
    takenAnyway: {?_takenAnyway},
  );

  /// This plan's letter as stored now, as its tab shows it: an edit to the
  /// trip's plans moves letters while the screen stays. Null when the trip
  /// has no other plans.
  String? get _letter => _trip?.plan?.letter;

  /// The way out where nothing carries on: other ways from where the rider is,
  /// or the trip searched again. Null for a journey that can't be saved.
  ({String label, VoidCallback onTap})? _otherWays(_Trip? trip) {
    if (trip != null) {
      return ItineraryListScreen.recoveryFor(context, trip.group, () => _now);
    }
    final journey = _asTrip();
    return journey == null
        ? null
        : ItineraryListScreen.waysOutOf(
            context,
            journey,
            () => _now,
            task: _backupTask,
          );
  }

  /// Opens [plan] in this screen's place, at once: switching plans is a
  /// sideways move, not a step deeper, and a slide would say it was one.
  void _openPlan(SavedTrip plan, {({int leg, double? top})? at}) {
    AppLog.info(
      _kLog,
      'Switched from Plan ${_letter ?? '?'} '
      'to Plan ${plan.letter ?? '?'}',
    );
    Haptics.lightTick();
    _showInstead(plan, at: at);
  }

  /// Shows [branch]'s way in the place of this one. Both are the same up to
  /// where they part, and that stays where it is on the screen: the rider sees
  /// what the tap changed.
  void _switchTo(_Trip trip, LineBranch branch) {
    final way = branch.way.way;
    final at = (
      leg: branch.way.place.rideIndex,
      top: _lineView.currentState?.topOf(branch.from),
    );
    if (branch.plan case final plan?) return _openPlan(plan, at: at);
    AppLog.info(_kLog, 'Switched to a way of the trip nobody saved');
    Haptics.lightTick();
    widget.replaceWith(
      context,
      ItineraryDetailScreen(
        itinerary: way.itinerary,
        wayOf: trip.group.id,
        fromName: trip.group.main.fromName,
        toName: way.parts.last.plan?.toName ?? trip.group.main.toName,
        options: widget.options,
        now: widget.now,
        openAtLeg: at.leg,
        openAtTop: at.top,
      ),
      atOnce: true,
    );
  }

  bool _isSavingWay = false;

  /// Keeps the way on screen as another plan of its trip. It is asked of the
  /// planner whole first: a journey with no id of its own opens in no other
  /// app.
  Future<void> _saveWay(_Trip trip) async {
    final open = _waysOf(trip).open;
    if (_isSavingWay || open == null) return;
    setState(() => _isSavingWay = true);
    Haptics.lightTick();
    try {
      final (:journey, :problem) = await JourneyGraphService.wayToKeep(open);
      if (!mounted) return;
      if (journey == null) {
        AppLog.info(_kLog, 'The planner turned the way down: ${problem?.name}');
        showValidationToast(context, cantKeepMessage(problem));
        return;
      }
      final plan = SavedTrip.fromItinerary(
        itinerary: journey,
        fromName: widget.fromName,
        toName: widget.toName,
      );
      await saveTrip(
        context,
        plan,
        task: AddPlan.to(trip.group.id),
        now: widget.now,
      );
      if (!mounted) return;
      final saved = SavedJourney.find(
        SavedTripsService.savedTripsListenable.value,
        plan.id,
        journey,
      )?.plan;
      if (saved != null) _showInstead(saved, at: _whereNow());
    } catch (e, stackTrace) {
      AppLog.error(
        _kLog,
        'Failed: save a way',
        error: e,
        stackTrace: stackTrace,
      );
      if (mounted)
        showValidationToast(context, 'Could not update saved trips.');
    } finally {
      if (mounted) setState(() => _isSavingWay = false);
    }
  }

  /// The first leg, and where on the screen its place stands: what opens in
  /// this one's place at it stands as this does.
  ({int leg, double? top}) _whereNow() =>
      (leg: 0, top: _lineView.currentState?.topOf(0));

  /// [plan]'s actions, from holding its tab: the sheet its ⋯ opens in the
  /// trip's edit dialog. Where the plan on screen goes, what is left of the
  /// trip takes its place.
  Future<void> _openPlanActions(_Trip trip, SavedTrip plan) async {
    Haptics.lightTick();
    final kind = await context.open(
      PlanActionsSheet(
        group: trip.group,
        plan: plan,
        isOnScreen: plan.id == trip.plan?.id,
      ),
    );
    if (kind == null || !mounted) return;
    AppLog.info(_kLog, 'Plan action from a tab: ${kind.name}');
    if (kind == PlanActionKind.open) return _openPlan(plan);
    await changePlan(context, trip.group, plan, kind);
    if (mounted) _showWhatIsLeftOf(trip.group);
  }

  /// Once the plan on screen is taken out of its trip [group], Plan A of what
  /// is left in its place. A trip with no other plan has nothing to show.
  void _showWhatIsLeftOf(TripGroup group) {
    if (_savedAs?.isWhole ?? false) return;
    // A way nobody saved is there for as long as its trip has plans.
    if (_trip != null) return;
    final left = _groupOf(group.id);
    if (left != null) _showInstead(left.main);
  }

  void _showInstead(SavedTrip plan, {({int leg, double? top})? at}) =>
      widget.replaceWith(
        context,
        ItineraryDetailScreen(
          itinerary: plan.itinerary,
          savedTrip: plan,
          options: widget.options,
          now: widget.now,
          openAtLeg: at?.leg,
          openAtTop: at?.top,
        ),
        atOnce: true,
      );

  /// Once this journey is saved joined on to a trip, that trip's plan in
  /// its place: the rider sees what they now have, not the stretch alone.
  void _openJoined(SavedTrip plan) {
    AppLog.info(_kLog, 'Opened the trip it was joined on to');
    _showInstead(plan);
  }

  /// The tabs of [trip]'s plans, and one more for the way on screen when that
  /// is none of them.
  List<PlanTab> _tabsOf(_Trip trip, TripWays ways, JourneyLine line) {
    final plans = trip.group.plans;
    final names = planNames([for (final plan in plans) plan.itinerary]);
    final working = openPlansOf(line, ways);
    PlanTab tabOf(SavedTrip plan, PlanName name) {
      final isOpen = plan.id == trip.plan?.id;
      final isOff = isOpen
          ? line.isOff
          : !line.isOver && !working.contains(plan.id);
      return PlanTab(
        plan: plan,
        name: name,
        journey: ways.all
            .firstWhere((way) => way.plan?.id == plan.id)
            .itinerary,
        look: plan.id == line.wayOn?.plan?.id
            ? PlanSignLook.needed
            : isOff
            ? PlanSignLook.lost
            : PlanSignLook.open,
        isOff: isOff,
      );
    }

    return [
      for (final (i, plan) in plans.indexed) tabOf(plan, names[i]!),
      if (trip.plan == null)
        PlanTab(
          plan: null,
          name: nameOfWay(
            _itinerary,
            beside: [for (final plan in plans) plan.itinerary],
          ),
          journey: _itinerary,
          isOff: line.isOff,
        ),
    ];
  }

  PlanTabs _tabs(_Trip trip, List<PlanTab> tabs) {
    final openId = trip.plan?.id;
    return PlanTabs(
      tabs: tabs,
      open: openId == null
          ? trip.group.plans.length
          : trip.group.plans.indexWhere((plan) => plan.id == openId),
      onOpen: _openPlan,
      onHold: (plan) => unawaited(_openPlanActions(trip, plan)),
      onSave: () => unawaited(_saveWay(trip)),
    );
  }

  _Drawn? _drawn;

  /// What the screen draws, worked out again only when the plans, the live
  /// times, what the rider asked to see or the minute changed: with several
  /// shared trains the ways of a trip are many, and the screen is built anew
  /// for every ride opened.
  _Drawn _draw(_Trip? trip) {
    final now = _now;
    final of = (
      journey: _itinerary,
      plans: SavedTripsService.savedTripsListenable.value,
      takenAnyway: _takenAnyway,
      minute: now.millisecondsSinceEpoch ~/ Duration.millisecondsPerMinute,
    );
    if (_drawn case final drawn? when drawn.isOf(of)) return drawn;
    final ways = trip == null ? null : _waysOf(trip);
    final line = _lineAt(now, trip?.group, ways);
    return _drawn = _Drawn(
      of,
      line: line,
      branches: ways == null ? const [] : lineBranchesOf(line, ways),
      tabs: trip == null ? const [] : _tabsOf(trip, ways!, line),
    );
  }

  /// The journey as its line draws it, with the clock read once, so that every
  /// row on screen agrees about where that is; with the way of [ways] that
  /// carries on once it breaks.
  JourneyLine _lineAt(DateTime now, TripGroup? group, TripWays? ways) {
    String? caught;
    JourneyLine draw({bool showsAnyway = false, WayOn? wayOn}) => JourneyLine(
      _itinerary,
      now: now,
      // Over once every plan is: see [_savedTripNotice].
      isOver:
          group?.isPastAt(now) ??
          widget.savedTrip?.isPastAt(now) ??
          _itinerary.endTime.isBefore(now),
      showsAnyway: showsAnyway,
      takenAnyway: caught,
      wayOn: wayOn,
      fromName:
          widget.fromName ?? widget.savedTrip?.fromName ?? widget.fromLabel,
      toName: widget.toName ?? widget.savedTrip?.toName ?? widget.toLabel,
    );

    var line = draw();
    // One missed ride after the other, up to the one they get: the last is where
    // it is shown to break. Nobody gets past one that doesn't run.
    while (_isTakenAnyway(line)) {
      final shown = draw(showsAnyway: true);
      final isMissed = line.missed != null;
      if (isMissed) {
        caught = nameOfRide(line.steps[line.lostRide!].ride!);
        line = draw();
      }
      if (isMissed && line.lostRide != null) continue;
      _logDayState('Shown past where it breaks');
      return shown;
    }
    if (line.lostRide == null) return line;
    final on = ways == null
        ? null
        : switch (line.atFirstStop) {
            final at? => wayOnFromFirstStop(ways, thereAt: at, now: now),
            null => wayOnOf(ways, now: now),
          };
    _logDayState(
      '${line.missed == null ? 'A ride is cancelled' : 'A change is missed'}: '
      '${on == null ? 'nothing carries on' : 'another way carries on'}',
    );
    return on == null ? line : draw(wayOn: on);
  }

  /// Whether the rider asked to see the journey past the ride [line] breaks at,
  /// or past a later one that runs.
  bool _isTakenAnyway(JourneyLine line) {
    final at = line.lostRide;
    if (at == null) return false;
    final lost = line.steps[at].ride!;
    if (line.missed == null) return nameOfRide(lost) == _takenAnyway;
    final caught = PlanBreak.lastCaught(_itinerary, {?_takenAnyway});
    return _itinerary.legs.indexOf(lost) <= caught;
  }

  /// Shows the journey past [ride] all the same, by [nameOfRide]; null folds it
  /// where it breaks first.
  void _takeAnyway(String? ride) {
    setState(() => _takenAnyway = ride);
    if (_savedAs case final saved? when saved.isWhole) {
      unawaited(SavedTripsService.takeAnyway(saved.plan.id, ride));
    }
  }

  Widget _buildScreen(BuildContext context) {
    final trip = _trip;
    final _Drawn(:line, :branches, :tabs) = _draw(trip);
    final isEmpty = _itinerary.legs.isEmpty;

    return ColoredBox(
      color: AppColors.white,
      child: SafeArea(
        child: CustomScrollView(
          controller: _scroll,
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            CupertinoSliverRefreshControl(onRefresh: _refreshRealTimeInfo),
            SliverToBoxAdapter(
              child: KeyedSubtree(
                key: _bar,
                child: ItineraryBar(
                  itinerary: _itinerary,
                  actions: _actions(),
                  isLost: line.isOff,
                  arrives: switch (line.wayOn?.itinerary) {
                    final way? => (at: way.endTime, tz: way.endTz),
                    null => null,
                  },
                  fare: FareText.of(
                    _itinerary,
                    isOpen: _ticketsOpen,
                    onTap: () => setState(() => _ticketsOpen = !_ticketsOpen),
                  ),
                ),
              ),
            ),
            if (!isEmpty)
              PinnedHeadSliver(
                isGrown: _isBarGone,
                child: ItineraryPinned(
                  key: _pinned,
                  line: line,
                  branches: branches,
                  tabs: trip == null ? null : _tabs(trip, tabs),
                  actions: _isBarGone ? _actions() : null,
                ),
              ),
            SliverPadding(
              padding: const EdgeInsets.only(bottom: 16),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_ticketsOpen)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                        child: TicketFares(ticketInfo: _itinerary.ticketInfo),
                      ),
                    const SizedBox(height: 10),
                    ?_savedTripNotice(
                      trip?.group,
                      isDrawn: line.lostFrom != null,
                    ),
                    JourneyCounts(
                      alerts: lineNotices(line).length,
                      calories: _calories(context),
                    ),
                    if (isEmpty)
                      _buildNoStepsMessage()
                    else
                      _buildLine(line, trip, branches),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 24,
                        children: [
                          TextAction(
                            icon: UiIcons.share,
                            label: ShareTripSheet.title,
                            onTap: _shareItinerary,
                          ),
                          if (!isEmpty)
                            TextAction(
                              icon: UiIcons.info,
                              label: 'All signs',
                              onTap: () => _openAllSigns(line),
                            ),
                        ],
                      ),
                    ),
                    LastUpdatedFooter(lastUpdated: _lastUpdated),
                    if (widget.savedTrip != null &&
                        !line.isOver &&
                        _showsPlannedTimes)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          'Scheduled times, live data isn\u2019t available yet',
                          textAlign: TextAlign.center,
                          style: AppText.caption,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  int? _calories(BuildContext context) =>
      context.read<ThemeProvider>().showCalories &&
          _itinerary.walkingDistance > 0
      ? _itinerary.calories
      : null;

  /// The trip's other views side by side, and save.
  Widget _actions() {
    final trip = _trip;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_itinerary.legs.isNotEmpty)
          ItineraryBarButton(
            icon: UiIcons.map,
            label: 'View the whole trip on the map',
            onTap: () =>
                context.open(ItineraryMapScreen(itinerary: _itinerary)),
          ),
        // Any journey that can be saved: the Mesh saves from it.
        if (_savedId != null)
          ItineraryBarButton(
            icon: UiIcons.mesh,
            label: 'View the whole trip in the Mesh',
            onTap: _openMesh,
          ),
        if (trip != null && trip.plan == null)
          ItineraryBarButton(
            icon: UiIcons.savedTrips,
            label: 'Save as another plan',
            onTap: () => unawaited(_saveWay(trip)),
          )
        else
          SaveTripButton(
            itinerary: _itinerary,
            fromName: widget.fromName ?? widget.savedTrip?.fromName,
            toName: widget.toName ?? widget.savedTrip?.toName,
            now: widget.now,
            onJoined: _openJoined,
            // A part of a plan was opened as a journey of its own, and stays.
            onRemoved: (journey) {
              if (journey.isWhole) _showWhatIsLeftOf(journey.group);
            },
            padding: const EdgeInsets.all(ItineraryBarButton.padding),
          ),
      ],
    );
  }

  /// The line, with [trip]'s other ways at their places on it.
  Widget _buildLine(
    JourneyLine line,
    _Trip? trip,
    List<LineBranch> branches,
  ) => JourneyLineView(
    line,
    key: _lineView,
    openRide: _openStepOf(line),
    onOtherWays: _otherWays(trip),
    branches: branches,
    hasPlans: trip != null,
    onSwitch: trip == null ? null : (branch) => _switchTo(trip, branch),
    onBackSign: trip == null
        ? null
        : (branch) => unawaited(_openBackSign(line, trip, branch)),
    earlier: !_canExtendStart
        ? null
        : (
            hint:
                'Arrive by '
                '${formatTime(_extensionTime(TripEnd.start), tz: _itinerary.startTz)}',
            onTap: () => unawaited(_extendTrip(TripEnd.start)),
          ),
    // From where nobody gets to there is nowhere to go on to.
    further: !_canExtendDestination || line.isOff
        ? null
        : (
            hint:
                'Leave after '
                '${formatTime(_extensionTime(TripEnd.destination), tz: _itinerary.endTz)}',
            onTap: () => unawaited(_extendTrip(TripEnd.destination)),
          ),
    onTap: (tap) => _tapped(line, tap),
    onBackup: (step) => _openGraphUpTo(
      line.steps[step].arriving!,
      along: line.itineraryAt(step),
    ),
    onStop: (ride, stop) => _openStopSheet(
      stopId: stop.stopId,
      stopName: stop.name,
      referenceTime: stop.departure ?? stop.arrival ?? ride.startTime,
      tz: stop.tz,
    ),
    onConnectionInfo: (ride) => context.open(ConnectionInfoScreen.ofRide(ride)),
  );

  void _openAllSigns(JourneyLine line) => context.open(
    SignsSheet(
      ride: line.steps
          .map((step) => step.ride)
          .nonNulls
          .where((ride) => ride.isRide)
          .firstOrNull,
    ),
  );

  Future<void> _openBackSign(
    JourneyLine line,
    _Trip trip,
    LineBranch branch,
  ) async {
    Haptics.lightTick();
    final action = await context.open(
      BackSheet(
        branch,
        onSwitch: () => _switchTo(trip, branch),
        onAllSigns: () => _openAllSigns(line),
      ),
    );
    if (mounted) action?.call();
  }

  int? _openStepOf(JourneyLine line) {
    final at = line.steps.indexWhere(
      (step) => step.isService && nameOfRide(step.ride!) == _openRide,
    );
    return at < 0 || line.isLost(at) ? null : at;
  }

  void _tapped(JourneyLine line, LineTap tap) {
    switch (tap.kind) {
      case LineTapKind.stops:
        final name = nameOfRide(line.steps[tap.step].ride!);
        setState(() => _openRide = _openRide == name ? null : name);
      case LineTapKind.showAnyway:
        final lost = line.steps[line.lostRide!].ride!;
        // A train that doesn't run is there to be read: its stops at once.
        if (line.missed == null) _openRide = nameOfRide(lost);
        _takeAnyway(nameOfRide(lost));
      case LineTapKind.departures:
        final here = line.steps[tap.step];
        _openStopSheet(
          stopId: here.stop!.stopId,
          stopName: here.stop!.name,
          referenceTime: here.starts,
          tz: here.tz,
        );
      case LineTapKind.change:
        unawaited(_openChange(line, tap.step));
      case LineTapKind.walkOnMap:
        _showLegOnMap(line.itineraryAt(tap.step), _legAt(line, tap.step));
    }
  }

  /// Which leg of its journey the ride or the walk at [step] is; -1 where it is
  /// neither.
  int _legAt(JourneyLine line, int step) {
    final here = line.steps[step];
    return line
        .itineraryAt(step)
        .legs
        .indexWhere((leg) => identical(leg, here.ride ?? here.walk));
  }

  /// What a walk, a change or a way by bike is in full: the way on the map, and
  /// another way on from there.
  Future<void> _openChange(JourneyLine line, int step) async {
    final here = line.steps[step];
    final journey = line.itineraryAt(step);
    final leg = _legAt(line, step);
    final arriving = here.arriving;
    final isLost = line.lostFrom == step + 1;
    final action = await context.open(
      ChangeSheet(
        line: line,
        step: step,
        onMap: leg < 0 ? null : () => _showLegOnMap(journey, leg),
        onBackup: arriving != null && line.offersBackup(step)
            ? () => _openGraphUpTo(arriving, along: journey)
            : null,
        onOtherWays: isLost || (here.ride?.cancelled ?? false)
            ? _otherWays(_trip)
            : null,
        onShowAnyway: isLost && line.isFolded
            ? () => _tapped(line, const LineTap(LineTapKind.showAnyway))
            : null,
        onAllSigns: () => _openAllSigns(line),
        onHide: !line.isBreak(step)
            ? null
            : () {
                _openRide = null;
                // Any ride before it they still get.
                _takeAnyway(line.takenAnyway);
              },
      ),
    );
    if (mounted) action?.call();
  }

  Widget _buildNoStepsMessage() => Padding(
    padding: const EdgeInsets.all(16),
    child: Center(
      child: Text(
        'No additional steps required for this journey.',
        style: AppText.bodyFaint,
      ),
    ),
  );

  void _shareItinerary() {
    if (_itinerary.legs.isEmpty) return;
    final journey = _itinerary;
    // A journey stitched together without the planner has no id of its
    // own to link by: it is asked for one now, for a stopover by the same
    // rides joined at the stations, while the sheet is already open.
    final linkId = (journey.id?.isEmpty ?? true)
        ? JourneyGraphService.shareableId(
            journey,
          ).timeout(_kShareLinkTimeout, onTimeout: () => null)
        : null;
    showShareTripSheet(
      context,
      itinerary: journey,
      linkId: linkId,
      fromName: widget.fromName ?? widget.savedTrip?.fromName,
      toName: widget.toName ?? widget.savedTrip?.toName,
      planLetter: _letter,
    );
  }
}
