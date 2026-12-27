import 'dart:async';

import 'package:transportia/widgets/share_trip_sheet.dart';
import 'package:flutter/cupertino.dart' show CupertinoSliverRefreshControl;
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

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
import '../navigation/tabs.dart';
import '../services/journey_graph_service.dart';
import '../services/itinerary_refresh_service.dart';
import '../services/saved_trips_service.dart';
import '../models/trip_group.dart';
import '../widgets/journey/trip_day_notice.dart';
import '../widgets/journey/plan_branch.dart';
import '../widgets/plan_actions_sheet.dart';
import '../widgets/plan_letter_tag.dart';
import '../utils/still_works.dart';
import '../utils/trip_plan_summary.dart';
import '../utils/trip_ways.dart';
import '../utils/trip_plan_relations.dart';
import '../utils/haptics.dart';
import '../services/routing_options_service.dart';
import '../services/transitous_geocode_service.dart';
import '../theme/app_colors.dart';
import '../theme/journey_metrics.dart';
import '../utils/changeover.dart';
import '../utils/color_utils.dart';
import '../navigation/routes.dart';
import '../utils/duration_formatter.dart';
import '../utils/itinerary_leg_utils.dart';
import '../utils/journey_graph.dart';
import '../utils/trip_match.dart' show TripEnd, shareEnd;
import '../utils/journey_colors.dart';
import '../utils/journey_progress.dart';
import '../utils/leg_helper.dart';
import '../utils/reported_time.dart';
import '../utils/time_utils.dart';
import '../widgets/custom_app_bar.dart';
import '../widgets/custom_card.dart';
import '../utils/leg_notices.dart';
import '../widgets/gtfs_fields_row.dart';
import '../widgets/journey/leg_notice_stack.dart';
import '../widgets/journey/spine_node.dart';
import '../widgets/journey/spine_row.dart';
import '../widgets/journey/trip_end_step.dart';
import '../widgets/info_chip.dart';
import '../widgets/last_updated_footer.dart';
import '../widgets/pressable_highlight.dart';
import '../widgets/route_badge_pill.dart';
import '../widgets/save_trip_button.dart';
import '../widgets/stop_departures_sheet.dart';
import 'connection_info_screen.dart';
import 'itinerary_list_screen.dart';
import 'itinerary_map_screen.dart';
import '../theme/app_text.dart';
import '../utils/log_caught.dart';
import '../utils/app_log.dart';
import 'location_search_screen.dart';
import '../widgets/validation_toast.dart';
import '../widgets/extend_trip_dialog.dart' show WhichPlansDialog;
import '../services/saved_places_service.dart' show SavedPlacesBucket;
import '../services/location_service.dart';
import '../models/my_location.dart';
import '../models/route_field_kind.dart';
import '../theme/text_formats.dart';
import '../widgets/buttons/text_action.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;

/// How long the share sheet's link rows wait on the planner for an id
/// before they give up and offer the text alone.
const _kShareLinkTimeout = Duration(seconds: 5);

/// Opens the [StopDeparturesSheet] for a tapped stop. Passed down through
/// the leg widgets so they don't need to know how the sheet is presented.
typedef OpenStopSheet =
    void Function({
      required String? stopId,
      required String stopName,
      required DateTime referenceTime,
    });

/// The first line of a node's text, and the first line of a stop's.
///
/// Both carry an explicit `height` because [SpineRow] centres its columns on
/// the node using a line height the caller states — measuring the real one
/// would need an intrinsic pass, and the height of an expanding leg is
/// mid-animation exactly when that would run.
const double kSpineNameLineHeight = 20;
const double kSpineStopLineHeight = 18;

/// A delay sits on its own line under the time it belongs to. Explicit for
/// the same reason: [SpineTimes] has to know how tall its own stack is.
const double kSpineDelayLineHeight = 14;

/// Where a minor stop's dot sits, measured from the row's top. Tighter than a
/// node's, because a passed-through stop is a smaller mark and does not need
/// a ring's worth of room.
const double kSpineMinorNodeCenter = 11;

final TextStyle kSpineNameStyle = TextFormats.calloutMedium.onLine(
  kSpineNameLineHeight,
);

final TextStyle kSpineStopStyle = TextFormats.subheadline.onLine(
  kSpineStopLineHeight,
);

/// One point on the line: what gets here, and what leaves.
///
/// Both columns that flank the spine — the times and the platforms — are built
/// from the same point, so they agree on whether there is an arrival line at
/// all. Without that agreement a row with an arrival *time* but no arrival
/// *platform* would print its two columns one line out of step.
class SpinePoint {
  final ReportedTime? arrival;
  final ReportedTime? departure;

  const SpinePoint._(this.arrival, this.departure);

  factory SpinePoint({
    DateTime? arrival,
    DateTime? departure,
    DateTime? scheduledArrival,
    DateTime? scheduledDeparture,
    bool arrivalIsLive = false,
    bool departureIsLive = false,
  }) {
    final gotHere = ReportedTime.from(
      arrival,
      scheduledArrival,
      isLive: arrivalIsLive,
    );
    final leaves = ReportedTime.from(
      departure,
      scheduledDeparture,
      isLive: departureIsLive,
    );
    // Arriving and leaving at the same moment is passing through, not waiting;
    // printing the number twice would say nothing.
    //
    // Which of the two to keep is not arbitrary. At a change, a live and late
    // arrival lands on the same minute as the walk that follows it, and a walk
    // has no real-time at all — so keeping the departure threw away the one
    // reading that came from an observation, and the row printed a plain
    // black time over a train that was ten minutes down. The same moment
    // described twice keeps the description that was observed.
    if (gotHere != null && leaves != null && gotHere.shown == leaves.shown) {
      final observed = gotHere.isLive && !leaves.isLive ? gotHere : leaves;
      return SpinePoint._(null, observed);
    }
    // A point with only an arrival is an end of the line: that time takes the
    // anchor, because there is no departure to give it to.
    if (leaves == null) return SpinePoint._(null, gotHere);
    return SpinePoint._(gotHere, leaves);
  }

  /// True when something is printed above the anchor, and therefore when the
  /// row has to reserve room for it.
  bool get showsArrival => arrival != null;

  bool get isEmpty => arrival == null && departure == null;

  /// The delay worth naming under the station: the one you act on, which is
  /// the departure's whenever there is one.
  Duration? get delayToShow => departure?.delay ?? arrival?.delay;
}

/// Two lines that mirror each other down the row: what arrives, light and
/// above the anchor, and what leaves, on it.
///
/// [reserveAbove] keeps the upper slot empty rather than collapsing it, so a
/// column with nothing to say up there still lines up with one that has.
class SpineStack extends StatelessWidget {
  const SpineStack({
    super.key,
    required this.anchor,
    required this.lineHeight,
    this.above,
    this.reserveAbove = false,
  });

  final Widget anchor;
  final Widget? above;
  final bool reserveAbove;
  final double lineHeight;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (above case final above?)
          above
        else if (reserveAbove)
          SizedBox(height: lineHeight),
        anchor,
      ],
    );
  }
}

/// When a service gets to a point on the line, and when it leaves again.
///
/// Both are the *real* times wherever the operator reports them; the planned
/// time is never printed beside them. Colour says which is which — see
/// [spineTimeColor].
class SpineTimes extends StatelessWidget {
  const SpineTimes({
    super.key,
    required this.point,
    this.compact = false,
    this.arrivalLost = false,
    this.departureLost = false,
  });

  final SpinePoint point;

  /// Whether the ride arriving here, or leaving, is cancelled: its time is
  /// then struck through, not the green of one running to time.
  final bool arrivalLost;
  final bool departureLost;

  static const double _lostAlpha = 0.45;

  /// The tighter type an intermediate stop gets.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (point.isEmpty) return const SizedBox.shrink();
    final lineHeight = compact ? kSpineStopLineHeight : kSpineNameLineHeight;

    return SpineStack(
      lineHeight: lineHeight,
      above: point.arrival == null
          ? null
          : _time(point.arrival!, isArrival: true, lineHeight: lineHeight),
      anchor: point.departure == null
          ? SizedBox(height: lineHeight)
          : _time(point.departure!, isArrival: false, lineHeight: lineHeight),
    );
  }

  Widget _time(
    ReportedTime time, {
    required bool isArrival,
    required double lineHeight,
  }) {
    final isLost = isArrival ? arrivalLost : departureLost;
    final color = isLost
        ? AppColors.black.withValues(alpha: _lostAlpha)
        : spineTimeColor(
            isLive: time.isLive,
            delay: time.delay,
            isArrival: isArrival,
          );
    return Text(
      formatTime(time.shown),
      // A time is one line. Half a clock reading over two would be worse than
      // a tight fit, and it would put the columns out of step.
      maxLines: 1,
      softWrap: false,
      style: (compact ? TextFormats.footnote : TextFormats.body)
          .onLine(lineHeight)
          .copyWith(
            color: color,
            decoration: isLost ? TextDecoration.lineThrough : null,
            decorationColor: color,
          ),
    );
  }
}

/// [leg]'s stretch of the line; faint for one that is cancelled, which takes
/// nobody along it.
Color _spineColor(BuildContext context, Leg leg) => leg.cancelled
    ? AppColors.black.withValues(alpha: 0.25)
    : legSpineColor(
        leg: leg,
        background: AppColors.white,
        accent: AppColors.accentOf(context),
      );

/// How late the service is, under the name of the station it is late at, in
/// [delayNoteColor].
///
/// One line, and the departure's whenever there is one: a station with an
/// arrival delay, a departure delay and both of their times stacked against it
/// is four numbers where a rider wanted one.
Widget? buildSpineDelay(SpinePoint point, {bool compact = false}) {
  final delay = point.delayToShow;
  if (delay == null) return null;
  final format = compact ? TextFormats.tiny : TextFormats.caption;
  return Padding(
    padding: const EdgeInsets.only(top: 1),
    child: Text(
      formatDelay(delay),
      maxLines: 1,
      softWrap: false,
      style: format
          .onLine(kSpineDelayLineHeight)
          .copyWith(color: delayNoteColor()),
    ),
  );
}

/// The platforms, laid out to mirror [SpineTimes] line for line.
///
/// The one you arrive at sits above in grey, the one you leave from on the
/// anchor in black — the same shape as the times beside them, so the eye can
/// read across.
class SpineTracks extends StatelessWidget {
  const SpineTracks({
    super.key,
    this.arrival,
    this.departure,
    this.placeholderForDeparture = false,
    required this.reserveAbove,
    this.compact = false,
  });

  final String? arrival;
  final String? departure;

  /// Marks an absent departure platform on the modes that run to numbered
  /// ones, where not knowing is itself worth saying.
  final bool placeholderForDeparture;

  final bool reserveAbove;
  final bool compact;

  static String? _clean(String? track) {
    final trimmed = track?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  @override
  Widget build(BuildContext context) {
    final lineHeight = compact ? kSpineStopLineHeight : kSpineNameLineHeight;
    final departure = _clean(this.departure);
    // The platform walked to is the platform departed from, so a change put
    // the same number on both lines — "Track 11" over "Track 11", true twice
    // and useful once. Where they really differ, both stay.
    final arrival = _clean(this.arrival) == departure
        ? null
        : _clean(this.arrival);

    if (arrival == null && departure == null && !placeholderForDeparture) {
      return const SizedBox.shrink();
    }

    return SpineStack(
      lineHeight: lineHeight,
      reserveAbove: reserveAbove,
      above: arrival == null
          ? null
          : _track(arrival, lineHeight: lineHeight, alpha: 0.4),
      anchor: departure != null
          ? _track(departure, lineHeight: lineHeight, alpha: 0.8)
          : _track('—', lineHeight: lineHeight, alpha: 0.3),
    );
  }

  Widget _track(
    String track, {
    required double lineHeight,
    required double alpha,
  }) {
    final format = compact ? TextFormats.caption : TextFormats.footnote;
    return Text(
      track == '—' ? 'Track —' : 'Track $track',
      maxLines: 1,
      softWrap: false,
      style: format
          .onLine(lineHeight)
          .copyWith(color: AppColors.black.withValues(alpha: alpha)),
    );
  }
}

/// How often the "updated N ago" line and the progress fade are redrawn.
const Duration _kAgoTick = Duration(seconds: 30);

const String _kLog = 'ItineraryDetail';

/// How long before a trip leaves it still offers to plan getting to it:
/// any later, there is no time left to search, pick and make a way there.
const Duration _kGetHereLead = Duration(minutes: 10);

/// Longer than any journey's cards are together: a list laid out this far
/// ahead is laid out whole.
const double _kWholeListExtent = 100000;

/// How far down the list, as a share of its height, the card it opens at
/// sits: low enough to show that the journey comes from somewhere above.
const double _kOpenAtAlignment = 0.06;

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

  /// The leg of [itinerary] to open scrolled to; null opens at the top.
  final int? openAtLeg;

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

  late Itinerary _itinerary;
  DateTime? _lastUpdated;
  bool _isRefreshing = false;

  /// Legs behind the traveller when last logged, so the log says when the
  /// journey moves on rather than every tick.
  int? _loggedLegsPassed;
  Timer? _agoTicker;
  ItineraryFreshness? _freshness;

  /// On the card of [ItineraryDetailScreen.openAtLeg].
  final GlobalKey _openAtKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _itinerary = widget.itinerary;
    if (widget.openAtLeg != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final card = _openAtKey.currentContext;
        if (card == null) return;
        unawaited(Scrollable.ensureVisible(card, alignment: _kOpenAtAlignment));
      });
    }

    // What the screen opens on, before the check below answers. A search
    // result was fetched moments ago; a saved trip carries whatever the last
    // live check folded into it, so it opens on those times and says how old
    // they are rather than showing the plan and claiming to know nothing.
    _lastUpdated = widget.savedTrip == null
        ? DateTime.now()
        : widget.savedTrip!.liveUpdatedAt;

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
    super.dispose();
  }

  void _openStopSheet({
    required String? stopId,
    required String stopName,
    required DateTime referenceTime,
  }) => showStopDeparturesSheet(
    context,
    stopId: stopId,
    stopName: stopName,
    referenceTime: referenceTime,
  );

  /// Opens the journey map on one leg.
  ///
  /// Walking, cycling and changing are the legs whose shape is the whole
  /// question — which side of the station, which exit, how far — and the
  /// answer is on the map rather than in the row. Transit legs keep their tap
  /// for expanding the stops they call at.
  void _showLegOnMap(int displayLegIndex) {
    Haptics.lightTick();
    context.open(
      ItineraryMapScreen(
        itinerary: _itinerary,
        initialLegIndex: displayLegIndex,
      ),
    );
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
      final result = await ItineraryRefreshService.refresh(
        _itinerary,
        options: await RoutingOptionsService.load(),
      );

      if (!mounted) return;

      // Only move the timestamp when live data actually arrived, so a pull
      // that reached nothing does not read as a successful refresh.
      final now = DateTime.now();
      setState(() {
        _freshness = result.freshness;
        if (result.didRefresh) {
          _itinerary = result.itinerary;
          _lastUpdated = now;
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
    } finally {
      // Cleared however the check ended: loading the options or the
      // refresh itself may throw, and left set, nothing would refresh
      // again until the screen closed.
      _isRefreshing = false;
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
  void _openGraphUpTo(Leg ride) {
    AppLog.info(_kLog, 'Looking for backups from a change');
    Haptics.lightTick();
    final saved = _savedAs;
    final plan = saved != null && _isPartWith(saved, ride) ? saved.plan : null;
    final journey = plan?.itinerary ?? _itinerary;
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
    if (_savedAs case SavedJourney(:final group)) {
      return (
        task: AddPlan.to(group.id),
        screen: ItineraryListScreen.plansOf(group, options: widget.options),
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

  /// The graph, fixed up to the ride that reaches the first change that
  /// will not be made: that ride is still being taken, and what to do from
  /// where it gets off is the question. The routing screen when no ride
  /// reaches it.
  void _findAlternativesFor(List<Changeover> changeovers) {
    final missed = changeovers.where((c) => c.isMissed).firstOrNull;
    if (missed?.arriving case final ride? when ride.isRide) {
      return _openGraphUpTo(ride);
    }
    AppLog.info(_kLog, 'No ride reaches the missed change: replanning');
    _replanFromHere();
  }

  /// Hands the routing screen a journey that still works, and stops there.
  ///
  /// Deliberately not a search. A rider whose connection has just broken is
  /// the last person to hand a fixed answer to — they may want a different
  /// destination, a later train, or to give up and walk. The fields arrive
  /// filled in and the Search button is theirs to press.
  void _replanFromHere() {
    final replan = replanFor(_itinerary.legs, DateTime.now());
    if (replan == null) return;

    context.goToTab(
      PlanJourney(
        RoutingParams(
          from: _suggestionFor(replan.from, 'replan-from'),
          to: _suggestionFor(replan.to, 'replan-to'),
          time: TimeSelection(dateTime: replan.departAt, isArriveBy: false),
        ),
      ),
    );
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

  /// Whether the trip can be made longer: it is one that can be saved.
  bool get _canExtend => _savedId != null && _itinerary.legs.isNotEmpty;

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

  /// What the trip's end is called: the name searched for where the
  /// planner only has "END".
  String get _destinationName => destinationLabel(
    _itinerary.legs,
    searched: widget.toName ?? widget.savedTrip?.toName ?? widget.toLabel,
  );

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
    final saved = _trip;
    if (saved == null) return false;
    if (shareEnd(saved.group.plans, end)) return true;
    final every = await context.open(
      WhichPlansDialog(group: saved.group, plan: saved.plan, end: end),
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
    type: place.isStop ? 'STOP' : 'PLACE',
  );

  /// The next time today or tomorrow that this trip's departure comes
  /// round, for repeating a journey already taken.
  DateTime _nextOccurrence(DateTime departure) {
    final local = departure.toLocal();
    final now = DateTime.now();
    final today = DateTime(
      now.year,
      now.month,
      now.day,
      local.hour,
      local.minute,
    );
    return today.isAfter(now) ? today : today.add(const Duration(days: 1));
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
  /// With [breakIsSaid], the trip's own notice already says what broke.
  Widget? _savedTripNotice(TripGroup? group, {required bool breakIsSaid}) {
    final trip = widget.savedTrip;
    if (trip == null) return null;

    // Over once every plan is: a rider who switched to a later plan is
    // still travelling after this one gets in.
    if (group?.isPastAt(_now) ?? trip.isPastAt(_now)) {
      return _JourneyNotice(
        icon: UiIcons.history,
        message: 'This trip has already happened.',
        actionLabel: 'Search again',
        onAction: () => _findAlternatives(
          trip,
          departAt: _nextOccurrence(trip.departureTime),
        ),
      );
    }

    final isCancelled =
        _freshness == ItineraryFreshness.changed ||
        _itinerary.legs.any((leg) => leg.cancelled);
    if (isCancelled && breakIsSaid) return null;
    if (isCancelled) {
      return _JourneyNotice(
        icon: UiIcons.warning,
        message: 'This connection has changed.',
        actionLabel: 'Find alternatives',
        tint: AppColors.disrupted,
        onAction: () => _findAlternatives(trip, departAt: trip.departureTime),
      );
    }

    if (_showsPlannedTimes) {
      return _JourneyNotice(
        icon: UiIcons.scheduledOnly,
        message: "Scheduled times — live data isn't available yet.",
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

  /// This connection's trip, when it is saved as a plan of one with others.
  /// Not for a part of a plan: it has none of its own to switch between.
  ({SavedTrip plan, TripGroup group})? get _trip => switch (_savedAs) {
    final saved? when saved.isWhole && saved.group.hasPlans => (
      plan: saved.plan,
      group: saved.group,
    ),
    _ => null,
  };

  /// This plan's letter as stored now, as its tab shows it: an edit to the
  /// trip's plans moves letters while the screen stays. Null when the trip
  /// has no other plans.
  String? get _letter => _trip?.plan.letter;

  /// On the day, for a plan of a trip: what still works when it breaks, or
  /// which plan takes over at a change at risk. Null when neither.
  Widget? _dayNotice(
    ({SavedTrip plan, TripGroup group}) trip,
    List<Changeover> changeovers, {
    required WorkingWay? stillMade,
  }) {
    final others = [
      for (final plan in trip.group.plans)
        if (plan.id != trip.plan.id) plan,
    ];
    final now = _now;
    if (PlanBreak.of(_itinerary) case final broken?) {
      final working = plansThatStillWork(_itinerary, others, now: now);
      final why = broken.cancelled != null
          ? 'a ride is cancelled'
          : 'a change will be missed';
      _logDayState(
        'Plan ${trip.plan.letter} broke: $why; '
        '${working.length} of ${others.length} other plan(s) still work',
      );
      return TripDayNotice.broken(
        message: breakMessage(broken, now: _now),
        working: working,
        stillMade: stillMadeMessage(stillMade),
        recovery: _recovery(trip.group, now),
      );
    }
    final risky = changeovers.where((c) => c.isAtRisk).firstOrNull;
    final arriving = risky?.arriving;
    if (risky == null || arriving == null) return null;
    final ifMissed = planIfMissed(
      _itinerary,
      others,
      _itinerary.legs.indexOf(arriving),
    );
    _logDayState(
      'Plan ${trip.plan.letter}: a change is at risk; '
      '${ifMissed == null ? 'no plan' : 'Plan ${ifMissed.plan.letter}'} '
      'takes over if it is missed',
    );
    // The row itself says how long is left; the notice is for the plan
    // that takes over.
    if (ifMissed == null) return null;
    return TripDayNotice.atRisk(
      message: atRiskMessage(risky),
      ifMissed: ifMissed,
    );
  }

  /// Once this plan broke on the day, the way that still gets in first, over
  /// all the trip's plans make together. Null when nothing still works.
  WorkingWay? _stillMade(({SavedTrip plan, TripGroup group}) trip) =>
      soonestArrival(
        TripWays(trip.group.plans, open: _itinerary, openAs: trip.plan),
        now: _now,
      );

  ({String label, VoidCallback onTap}) _recovery(
    TripGroup group,
    DateTime now,
  ) => ItineraryListScreen.recoveryFor(context, group, now);

  /// Opens [plan] in this screen's place, at once: switching plans is a
  /// sideways move, not a step deeper, and a slide would say it was one.
  void _openPlan(SavedTrip plan) {
    AppLog.info(
      _kLog,
      'Switched from Plan ${_letter ?? '?'} '
      'to Plan ${plan.letter ?? '?'}',
    );
    Haptics.lightTick();
    _showInstead(plan);
  }

  /// [plan]'s actions, from holding its tab: the sheet its ⋯ opens in the
  /// trip's edit dialog. Where the plan on screen goes, what is left of the
  /// trip takes its place.
  Future<void> _openPlanActions(
    ({SavedTrip plan, TripGroup group}) trip,
    SavedTrip plan,
  ) async {
    Haptics.lightTick();
    final kind = await context.open(
      PlanActionsSheet(
        group: trip.group,
        plan: plan,
        isOnScreen: plan.id == trip.plan.id,
      ),
    );
    if (kind == null || !mounted) return;
    AppLog.info(_kLog, 'Plan action from a tab: ${kind.name}');
    if (kind == PlanActionKind.open) return _openPlan(plan);
    await changePlan(context, trip.group, plan, kind);
    if (!mounted) return;
    if (_savedAs?.isWhole ?? false) return;
    final left = TripGroup.fromTrips(
      SavedTripsService.savedTripsListenable.value,
    ).where((g) => g.id == trip.group.id).firstOrNull;
    if (left != null) _showInstead(left.main);
  }

  void _showInstead(SavedTrip plan) => widget.replaceWith(
    context,
    ItineraryDetailScreen(
      itinerary: plan.itinerary,
      savedTrip: plan,
      options: widget.options,
      now: widget.now,
    ),
    atOnce: true,
  );

  /// Once this journey is saved joined on to a trip, that trip's plan in
  /// its place: the rider sees what they now have, not the stretch alone.
  void _openJoined(SavedTrip plan) {
    AppLog.info(_kLog, 'Opened the trip it was joined on to');
    _showInstead(plan);
  }

  /// Every other plan of [trip], as a branch card at its place in this
  /// plan's timeline: after the returned display index, -1 before all.
  Map<int, List<Widget>> _branches(
    ({SavedTrip plan, TripGroup group}) trip,
    List<DisplayLegInfo> displayLegs,
  ) {
    final slots = <int, List<Widget>>{};
    // On the day, once this plan has broken: the plans that no longer work
    // say so and why, as the trip's card does, rather than offering a
    // backup whose train has gone.
    final now = _now;
    final broken = PlanBreak.of(_itinerary);
    final working = broken == null
        ? null
        : {
            for (final option in plansThatStillWork(_itinerary, [
              for (final plan in trip.group.plans)
                if (plan.id != trip.plan.id) plan,
            ], now: now))
              option.plan.id: option,
          };
    // Within one place, the backup for a missed change first, then by when
    // each leaves: the order a rider standing there would want them.
    final others =
        [
          for (final other in trip.group.plans)
            if (other.id != trip.plan.id)
              (plan: other, relation: relatePlans(_itinerary, other.itinerary)),
        ]..sort((a, b) {
          final aBackup = a.relation.role == PlanRole.missedChange;
          final bBackup = b.relation.role == PlanRole.missedChange;
          if (aBackup != bBackup) return aBackup ? -1 : 1;
          return a.plan.departureTime.compareTo(b.plan.departureTime);
        });
    final firstRide = _itinerary.legs.indexWhere((l) => l.isRide);
    for (final (plan: other, :relation) in others) {
      final letter = other.letter ?? '';
      final option = working?[other.id];
      // One that works only from a place on the way is shown there, and not
      // where it would have been boarded before what broke it.
      final onlyFrom = option?.onlyFrom;
      var point =
          onlyFrom ??
          relation.branchPoint ??
          relation.joiningPoints.firstOrNull;
      // A plan leaving from the start another time, or another way, is
      // no branch there: it is shown where it comes back on to this plan's
      // way, on a branch joining the rail. Meeting only at the destination,
      // it rejoins nowhere and sits at the start, saying what it is.
      final atStart =
          point == null || (!point.onArrival && point.legIndex == firstRide);
      final changes =
          relation.role == PlanRole.missedChange ||
          relation.role == PlanRole.earlierFromChange;
      JoiningPoint? rejoin;
      if (atStart && !changes && onlyFrom == null) {
        rejoin = rejoinPoint(_itinerary, other.itinerary);
        point = rejoin;
      }
      // The card's badge names a line it goes via.
      final via = switch (relation.viaStation) {
        final station? => ', via $station',
        null => '',
      };
      final lost = working != null && option == null;
      final title = lost
          ? 'Plan $letter no longer works'
          : onlyFrom != null
          ? 'Plan $letter goes on from here'
          : switch (relation.role) {
              // Nothing to miss: the ride on from here doesn't run.
              PlanRole.missedChange when broken?.cancelled != null =>
                'Plan $letter goes on from here',
              PlanRole.missedChange => 'Plan $letter, if you miss this change',
              PlanRole.earlierFromChange => 'Plan $letter goes on from here',
              _ when rejoin != null => 'Plan $letter rejoins here',
              _ when point != null => 'Plan $letter also leaves from here$via',
              _ => 'Plan $letter: ${relation.wording}',
            };
      final ride =
          point?.ride ??
          other.itinerary.legs.where((l) => l.isRide).firstOrNull;
      final leaves = ride == null
          ? formatTime(other.departureTime)
          : formatTime(ride.startTime);
      // Rejoining is where, not when: a plan through here before this one
      // gets here says so, or the card reads as a switch still to make.
      final earlier = switch (rejoin) {
        final at? => _earlierBy(at),
        null => null,
      };
      slots
          .putIfAbsent(branchSlot(displayLegs, point), () => [])
          .add(
            PlanBranchCard(
              letter: letter,
              title: title,
              ride: lost ? null : ride,
              detail: lost
                  ? whyNoLongerWorks(_itinerary, other, now: now)
                  : '$leaves · arr ${formatTime(other.arrivalTime)}'
                        '${earlier == null ? '' : ' · $earlier earlier'}',
              lost: lost,
              rejoins: rejoin != null,
              onTap: () => _openPlan(other),
            ),
          );
    }
    return slots;
  }

  /// How long before this plan is at [at] the other plan's ride leaves
  /// there, as "1h 12m"; null when it leaves after, a ride still to catch.
  String? _earlierBy(JoiningPoint at) {
    final leg = _itinerary.legs[at.legIndex];
    final here = at.onArrival ? leg.endTime : leg.startTime;
    final gap = here.difference(at.ride.startTime);
    if (gap.inMinutes < 1) return null;
    return formatDuration(gap.inSeconds);
  }

  Widget _buildScreen(BuildContext context) {
    final displayLegs = buildDisplayLegs(_itinerary.legs);
    final changeovers = changeoversOf(displayLegs);
    // Read once per build so every row on screen agrees about where the
    // traveller is. `_agoTicker` already rebuilds twice a minute, which is
    // what makes the fade advance without any machinery of its own.
    final progress = JourneyProgress(_now);
    final trip = _trip;
    final branches = trip == null
        ? const <int, List<Widget>>{}
        : _branches(trip, displayLegs);
    final role = trip == null || trip.plan.isMainPlan
        ? null
        : summarizePlan(trip.group.main, trip.plan).relation;
    final broken = trip != null && PlanBreak.of(_itinerary) != null;
    final stillMade = broken ? _stillMade(trip) : null;
    final dayNotice = trip == null
        ? null
        : _dayNotice(trip, changeovers, stillMade: stillMade);
    final arrivalLost =
        broken && !(stillMade?.keepsArrivalOf(_itinerary) ?? false);
    final savedTripNotice = _savedTripNotice(trip?.group, breakIsSaid: broken);
    final arrivalInstead = stillMade == null || !arrivalLost
        ? null
        : (
            letter: stillMade.way.plan?.letter,
            leaves: stillMade.leavesFrom(_itinerary),
            time: stillMade.arrives,
          );

    return Container(
      color: AppColors.white,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CustomAppBar(
              title: 'Itinerary details',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Any journey that can be saved: the Mesh saves from it.
                  if (_savedId != null) ...[
                    TripMeshButton(onTap: _openMesh),
                    // Apart enough that a thumb aimed at one never takes the
                    // other.
                    const SizedBox(width: 16),
                  ],
                  SaveTripButton(
                    itinerary: _itinerary,
                    fromName: widget.fromName ?? widget.savedTrip?.fromName,
                    toName: widget.toName ?? widget.savedTrip?.toName,
                    now: widget.now,
                    onJoined: _openJoined,
                  ),
                ],
              ),
            ),
            if (trip != null)
              PlanSwitcher(
                plans: trip.group.plans,
                selectedId: trip.plan.id,
                onSelect: _openPlan,
                onLongPress: (plan) => unawaited(_openPlanActions(trip, plan)),
              ),
            if (trip != null && role != null)
              PlanRoleLine(letter: trip.plan.letter ?? '', role: role.wording),
            JourneyOverviewWidget(
              itinerary: _itinerary,
              // A trip's own notice says what still works, and how else to
              // get there; the generic banner would say it twice.
              changeovers: dayNotice == null ? changeovers : const [],
              onFindAlternatives: () => _findAlternativesFor(changeovers),
              arrivalLost: arrivalLost,
              arrivalInstead: arrivalInstead,
            ),
            ?dayNotice,
            if (savedTripNotice != null) savedTripNotice,
            Expanded(
              child: _buildDetailList(
                displayLegs,
                changeovers,
                progress,
                branches: branches,
                sharedUntil: switch (role?.role) {
                  PlanRole.missedChange ||
                  PlanRole.earlierFromChange => role!.station,
                  _ => null,
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The cards under the overview, in the order they are read.
  ///
  /// Each section is a builder rather than a widget so the list stays lazy,
  /// and the delegate indexes into it rather than reconstructing where each
  /// card falls from a running count.
  ///
  /// [branches] are the trip's other plans, after the display index they
  /// part at (-1: before the first leg); a change with one there has no
  /// backup link of its own. [sharedUntil] names the change this plan rides
  /// to with Plan A.
  List<Widget Function()> _buildDetailSections(
    List<DisplayLegInfo> displayLegs,
    List<Changeover> changeovers,
    JourneyProgress progress, {
    Map<int, List<Widget>> branches = const {},
    String? sharedUntil,
  }) {
    return [
      if (sharedUntil != null)
        () => SharedWithPlanLabel(letter: kMainPlanLetter, until: sharedUntil),
      for (final card in branches[-1] ?? const <Widget>[]) () => card,
      // Straight above the first station, so its line leads into it.
      if (_canExtendStart && displayLegs.isNotEmpty)
        () => TripEndStep.before(
          hint: 'Arrive by ${formatTime(_extensionTime(TripEnd.start))}',
          onTap: () => unawaited(_extendTrip(TripEnd.start)),
        ),
      if (displayLegs.isEmpty)
        _buildNoStepsMessage
      else
        for (int i = 0; i < displayLegs.length; i++) ...[
          () => KeyedSubtree(
            key: i == widget.openAtLeg ? _openAtKey : null,
            child: _buildLegCard(
              displayLegs,
              changeovers,
              progress,
              i,
              branchedAfter: branches.keys.toSet(),
            ),
          ),
          for (final card in branches[i] ?? const <Widget>[]) () => card,
        ],
      if (_itinerary.legs.isNotEmpty)
        () => FinishLegCard(
          leg: _itinerary.legs.last,
          name: _destinationName,
          arrivalTime: _itinerary.endTime,
          totalDuration: _itinerary.duration,
          openStopSheet: _openStopSheet,
          progress: progress,
          goesFurther: _canExtendDestination,
        ),
      if (_canExtendDestination)
        () => TripEndStep.after(
          hint:
              'Leave after '
              '${formatTime(_extensionTime(TripEnd.destination))}',
          onTap: () => unawaited(_extendTrip(TripEnd.destination)),
        ),
      () => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: TextAction(
            icon: UiIcons.share,
            label: ShareTripSheet.title,
            onTap: _shareItinerary,
          ),
        ),
      ),
      () => LastUpdatedFooter(lastUpdated: _lastUpdated),
    ];
  }

  Widget _buildDetailList(
    List<DisplayLegInfo> displayLegs,
    List<Changeover> changeovers,
    JourneyProgress progress, {
    Map<int, List<Widget>> branches = const {},
    String? sharedUntil,
  }) {
    final sections = _buildDetailSections(
      displayLegs,
      changeovers,
      progress,
      branches: branches,
      sharedUntil: sharedUntil,
    );
    return CustomScrollView(
      // The card to open at has to be laid out to be scrolled to.
      cacheExtent: widget.openAtLeg == null ? null : _kWholeListExtent,
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        CupertinoSliverRefreshControl(onRefresh: _refreshRealTimeInfo),
        SliverPadding(
          padding: const EdgeInsets.only(bottom: 16),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) => sections[index](),
              childCount: sections.length,
            ),
          ),
        ),
      ],
    );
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

  Widget _buildLegCard(
    List<DisplayLegInfo> displayLegs,
    List<Changeover> changeovers,
    JourneyProgress progress,
    int legIndex, {
    Set<int> branchedAfter = const {},
  }) {
    final entry = displayLegs[legIndex];
    // A node belongs to the leg arriving at it as well as the one leaving it,
    // and where those times differ you waited there.
    final previous = legIndex > 0 ? displayLegs[legIndex - 1].leg : null;

    if (entry.isTransfer) {
      return TransferLegCard(
        leg: entry.leg,
        previousLeg: previous,
        // A plan that branches off here shows its own way on.
        onBackup:
            !branchedAfter.contains(legIndex) &&
                previous != null &&
                previous.isRide
            ? () => _openGraphUpTo(previous)
            : null,
        changeover: changeovers
            .where((c) => identical(c.transfer, entry.leg))
            .firstOrNull,
        openStopSheet: _openStopSheet,
        onShowOnMap: () => _showLegOnMap(legIndex),
        progress: progress,
        now: _now,
      );
    }
    return LegDetailsWidget(
      leg: entry.leg,
      // The planner calls a start that was a coordinate "START".
      placeName: legIndex == 0
          ? endpointLabel(
              entry.leg.fromName,
              searched:
                  widget.fromName ??
                  widget.savedTrip?.fromName ??
                  widget.fromLabel,
              fallback: 'Start',
            )
          : null,
      previousLeg: previous,
      openStopSheet: _openStopSheet,
      onShowOnMap: () => _showLegOnMap(legIndex),
      progress: progress,
      // Boarded straight off another ride: a change with no walk to carry
      // it. A plan branching off there, under that ride, shows its own.
      onBackup:
          !branchedAfter.contains(legIndex - 1) &&
              entry.leg.isRide &&
              previous != null &&
              previous.isRide
          ? () => _openGraphUpTo(previous)
          : null,
    );
  }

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

/// A short line about the journey's current state, with the one action that
/// makes sense for it: it has already happened, its connection has changed,
/// or a change on it can no longer be made.
class _JourneyNotice extends StatelessWidget {
  const _JourneyNotice({
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.tint,
    this.margin = const EdgeInsets.fromLTRB(12, 0, 12, 8),
  });

  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Color? tint;

  /// Zero inside the overview, which supplies its own padding.
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) {
    final color = tint ?? AppColors.accentOf(context);
    final actionLabel = this.actionLabel;

    return CustomCard.filled(
      margin: margin,
      padding: const EdgeInsets.all(12),
      backgroundColor: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(12),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextFormats.footnote.copyWith(
                color: AppColors.black.withValues(alpha: 0.8),
              ),
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(width: 8),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onAction,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    actionLabel,
                    style: TextFormats.footnote.copyWith(color: color),
                  ),
                  const SizedBox(width: 2),
                  Icon(UiIcons.next, size: 15, color: color),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class JourneyOverviewWidget extends StatefulWidget {
  final Itinerary itinerary;

  /// Every change in the journey, already judged.
  ///
  /// Passed in rather than worked out here, so the banner and the row it
  /// points at cannot end up disagreeing about which change is broken.
  final List<Changeover> changeovers;

  final VoidCallback? onFindAlternatives;

  /// Whether the arrival is likely lost: a saved plan that broke on the day.
  /// Its time is then struck through.
  final bool arrivalLost;

  /// When the way that still works gets in, shown beside a lost arrival; its
  /// letter where it is one of the trip's plans.
  final ({String? letter, DateTime leaves, DateTime time})? arrivalInstead;

  const JourneyOverviewWidget({
    super.key,
    required this.itinerary,
    this.changeovers = const [],
    this.onFindAlternatives,
    this.arrivalLost = false,
    this.arrivalInstead,
  });

  /// The heading over a journey that no longer connects.
  ///
  /// Names the first break, because that is the one you reach and the one the
  /// search below starts from; a count carries the rest without listing
  /// stations nobody has got to yet.
  static String missedChangeMessage(List<Changeover> missed) {
    final first = 'You’ll likely miss the change at ${missed.first.placeName}.';
    if (missed.length == 1) return first;
    final rest = missed.length - 1;
    return '$first ${rest == 1 ? '1 more change' : '$rest more changes'} '
        'after it likely won’t be made either.';
  }

  @override
  State<JourneyOverviewWidget> createState() => _JourneyOverviewWidgetState();
}

class _JourneyOverviewWidgetState extends State<JourneyOverviewWidget> {
  /// Whether the fares under the price are showing.
  bool _ticketsOpen = false;

  /// The arrival time; when it is likely lost, struck through, with when the
  /// plan that still works gets in under it.
  Widget _arrival() {
    final time = formatTime(itinerary.endTime);
    final style = TextFormats.titleRegular.copyWith(color: AppColors.black);
    if (!widget.arrivalLost) return Text(time, style: style);
    final instead = widget.arrivalInstead;
    final insteadTime = instead == null ? null : formatTime(instead.time);
    return Semantics(
      label: instead == null
          ? 'Arrival $time, likely missed'
          : 'Arrival $time, likely missed. '
                '${_insteadName(instead.letter)} arrives $insteadTime',
      excludeSemantics: true,
      // The arrival still made is the figure to read; the lost one stays
      // above it, small and struck, so the change is plain.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            time,
            style: (instead == null ? style : AppText.body).copyWith(
              color: AppColors.black.withValues(alpha: 0.45),
              decoration: TextDecoration.lineThrough,
              decorationColor: AppColors.black.withValues(alpha: 0.45),
            ),
          ),
          if (instead != null)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (instead.letter case final letter?) ...[
                  PlanLetterTag(letter: letter, size: 20),
                  const SizedBox(width: 6),
                ],
                // Shrinks rather than overflow in the arrival's third of
                // the row at large text sizes.
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(insteadTime!, style: style),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  /// The notice says which plans a way without a letter takes.
  static String _insteadName(String? letter) =>
      letter == null ? 'The way that still works' : 'Plan $letter';

  /// How long the journey takes; when its arrival is lost to a plan that
  /// still works, struck like the arrival, with how long that one takes.
  List<Widget> _duration() {
    final planned = formatDuration(itinerary.duration);
    final instead = widget.arrivalInstead;
    if (!widget.arrivalLost || instead == null) {
      return [Text(planned, style: AppText.body)];
    }
    final takes = formatDuration(
      instead.time.difference(instead.leaves).inSeconds,
    );
    final struck = AppColors.black.withValues(alpha: 0.45);
    return [
      Text(
        planned,
        semanticsLabel: '$planned, likely not',
        style: AppText.caption.copyWith(
          color: struck,
          decoration: TextDecoration.lineThrough,
          decorationColor: struck,
        ),
      ),
      Text(
        takes,
        semanticsLabel: '${_insteadName(instead.letter)} takes $takes',
        style: AppText.body,
      ),
    ];
  }

  Itinerary get itinerary => widget.itinerary;
  List<Changeover> get changeovers => widget.changeovers;
  VoidCallback? get onFindAlternatives => widget.onFindAlternatives;

  @override
  Widget build(BuildContext context) {
    final showCalories = context.select<ThemeProvider, bool>(
      (theme) => theme.showCalories,
    );
    // No box. It is the head of the journey, not a notice about it, and the
    // spine below it is boxless too — a card here made the screen read as a
    // card followed by a drawing. A rule and some air separate it instead,
    // and its padding matches the rows' so the map icon lands on the same
    // right edge as every leg's.
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        JourneyMetrics.screenPadding,
        4,
        JourneyMetrics.screenPadding,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            // The labels stay level when a struck arrival makes its column
            // taller.
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Departure', style: AppText.caption),
                    const SizedBox(height: 4),
                    Text(
                      formatTime(itinerary.startTime),
                      style: TextFormats.titleRegular.copyWith(
                        color: AppColors.black,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(formatDate(itinerary.startTime), style: AppText.body),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  children: [
                    const Icon(UiIcons.duration, size: 20),
                    const SizedBox(height: 4),
                    ..._duration(),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('Arrival', style: AppText.caption),
                    const SizedBox(height: 4),
                    _arrival(),
                    const SizedBox(height: 2),
                    // The day of the arrival to read: the one still made,
                    // where another plan's stands in for a lost one.
                    Text(
                      formatDate(
                        widget.arrivalLost
                            ? widget.arrivalInstead?.time ?? itinerary.endTime
                            : itinerary.endTime,
                      ),
                      textAlign: TextAlign.end,
                      style: AppText.body,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              // Given the row's width so it can wrap: sized by its chips, a
              // journey with transfers, calories, a fare and alerts ran off
              // the right edge of a narrow phone.
              Expanded(
                child: Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  children: [
                    _buildStatChip(
                      UiIcons.changes,
                      '${itinerary.transfers}',
                      itinerary.transfers == 1 ? 'transfer' : 'transfers',
                    ),
                    if (showCalories && itinerary.walkingDistance > 0)
                      _buildStatChip(
                        UiIcons.calories,
                        '${itinerary.calories}',
                        'cal',
                      ),
                    if (itinerary.hasTicketInfo)
                      _buildTicketChip()
                    else if (itinerary.fare != null &&
                        itinerary.fare!.amount > 0)
                      _buildStatChip(
                        UiIcons.fare,
                        '${itinerary.fare!.amount.toStringAsFixed(2)}',
                        itinerary.fare!.currency,
                      ),
                    // The blocks below, counted: an alert said on two stops is
                    // one block, and a missed change is one too.
                    if (journeyNotices(itinerary.legs).length case final count
                        when count > 0)
                      _buildStatChip(
                        UiIcons.warning,
                        '$count',
                        count == 1 ? 'alert' : 'alerts',
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              GestureDetector(
                onTap: () {
                  context.open(ItineraryMapScreen(itinerary: itinerary));
                },
                child: Semantics(
                  button: true,
                  label: 'Show the whole journey on the map',
                  child: Icon(
                    UiIcons.map,
                    // The same size the legs use, on the same edge.
                    size: 16,
                    color: AppColors.accentOf(context),
                  ),
                ),
              ),
            ],
          ),
          // Under the price that opens them and boxless like the rest of the
          // head: the tickets are for the whole journey, not for a leg.
          if (_ticketsOpen) ...[
            const SizedBox(height: 12),
            TicketFares(ticketInfo: itinerary.ticketInfo),
          ],
          // Above the rule, because it is a fact about this journey rather
          // than a note appended to it: whatever the times below say, they
          // stop being true here.
          if ([
                for (final c in changeovers)
                  if (c.isMissed) c,
              ]
              case final missed when missed.isNotEmpty) ...[
            const SizedBox(height: 14),
            _JourneyNotice(
              icon: UiIcons.problem,
              message: JourneyOverviewWidget.missedChangeMessage(missed),
              tint: kMissedChangeColor,
              margin: EdgeInsets.zero,
              // The same words the cancelled-trip notice uses, since it is
              // the same offer.
              actionLabel: onFindAlternatives == null
                  ? null
                  : 'Find alternatives',
              onAction: onFindAlternatives,
            ),
          ],
          const SizedBox(height: 14),
          Container(height: 1, color: AppColors.black.withValues(alpha: 0.08)),
          const SizedBox(height: 18),
        ],
      ),
    );
  }

  /// The price, in the accent colour because it opens the fares. Says
  /// "tickets" where the planner gave fares but no total.
  Widget _buildTicketChip() {
    final accent = AppColors.accentOf(context);
    final fare = itinerary.fare;
    final price = fare != null && fare.amount > 0
        ? '${fare.amount.toStringAsFixed(2)} ${fare.currency}'
        : 'Tickets';
    return Semantics(
      button: true,
      expanded: _ticketsOpen,
      label: 'Ticket information, $price',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _ticketsOpen = !_ticketsOpen),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(UiIcons.fare, size: 16, color: accent),
            const SizedBox(width: 4),
            Text(price, style: TextFormats.body.copyWith(color: accent)),
          ],
        ),
      ),
    );
  }

  Widget _buildStatChip(IconData icon, String value, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: AppColors.black.withValues(alpha: 0.6)),
        const SizedBox(width: 4),
        Text(
          '$value $label',
          style: TextFormats.body.copyWith(
            color: AppColors.black.withValues(alpha: 0.8),
          ),
        ),
      ],
    );
  }
}

/// The fares the planner gave for a journey, each with what it is valid
/// for and where to buy it.
class TicketFares extends StatefulWidget {
  final List<FareLegInfo> ticketInfo;

  const TicketFares({super.key, required this.ticketInfo});

  @override
  State<TicketFares> createState() => _TicketFaresState();
}

class _TicketFaresState extends State<TicketFares> {
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: widget.ticketInfo.map(_buildFareLegOptions).toList(),
    );
  }

  Widget _buildFareLegOptions(FareLegInfo legInfo) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (legInfo.routeBadges.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                runSpacing: 4,
                children: [
                  Text(
                    'Valid for',
                    style: TextFormats.caption.copyWith(color: AppColors.faint),
                  ),
                  ...legInfo.routeBadges.map(_buildRouteBadge),
                ],
              ),
            ),
          ...legInfo.options.map(_buildFareOption),
          if (legInfo.ticketUrl != null || legInfo.fareUrl != null)
            _buildFareLink(legInfo),
        ],
      ),
    );
  }

  /// A direct ticket-purchase link where the agency gives one, and its
  /// general fare page otherwise; never both.
  Widget _buildFareLink(FareLegInfo legInfo) {
    final isTicketLink = legInfo.ticketUrl != null;
    final url = legInfo.ticketUrl ?? legInfo.fareUrl!;
    final accent = AppColors.accentOf(context);
    // Under the prices it buys, on their right edge. The highlight pads its
    // text by 10, so the row is nudged out by that much for the text itself
    // to line up.
    return Align(
      alignment: Alignment.centerRight,
      child: Transform.translate(
        offset: const Offset(10, 0),
        child: PressableHighlight(
          onPressed: () => unawaited(_openFareUrl(url)),
          borderRadius: BorderRadius.circular(8),
          enableHaptics: false,
          child: Text(
            isTicketLink ? 'Buy tickets' : 'More info',
            style: TextFormats.footnote.copyWith(color: accent),
          ),
        ),
      ),
    );
  }

  Future<void> _openFareUrl(String url) async {
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e, stack) {
      // A link that will not open has nothing to fall back to.
      logCaught(e, stack, name: _kLog, context: 'opening a link');
    }
  }

  Widget _buildRouteBadge(RouteBadge badge) {
    final routeColor = lineColor(badge.routeColor);
    return RouteBadgePill(
      label: badge.name,
      background: routeColor ?? AppColors.accentOf(context),
      foreground: routeColor == null
          ? AppColors.onFill
          : onLineColor(routeColor, badge.routeTextColor),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
    );
  }

  Widget _buildFareOption(FareOption option) {
    final label = option.products.map((p) => p.name).join(' + ');
    final price = option.products
        .map((p) => '${p.amount.toStringAsFixed(2)} ${p.currency}')
        .join(' + ');
    final media = option.products
        .map((p) => p.fareMediaName)
        .whereType<String>()
        .where((m) => m.isNotEmpty)
        .toSet()
        .join(', ');

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextFormats.body.copyWith(
                    color: AppColors.black.withValues(alpha: 0.8),
                  ),
                ),
                if (media.isNotEmpty) Text(media, style: AppText.caption),
              ],
            ),
          ),
          Text(price, style: AppText.body),
        ],
      ),
    );
  }
}

class LegDetailsWidget extends StatefulWidget {
  final Leg leg;
  final OpenStopSheet openStopSheet;

  /// What the place the leg leaves from is called, where that is not the
  /// planner's name for it.
  final String? placeName;

  /// Used by street legs, whose row cannot show which way they actually go.
  final VoidCallback? onShowOnMap;

  /// The leg that arrives at this one's node.
  ///
  /// A node belongs to two legs at once — one gets in, the other leaves — and
  /// where those times differ you waited there. Without this the row could
  /// only show the departure.
  final Leg? previousLeg;

  /// Where the clock says the traveller has got to, which decides how much of
  /// this leg's line is drawn as already ridden.
  final JourneyProgress progress;

  /// Other ways on from where this ride is boarded, when that is straight
  /// off the ride before. That is a change too, but with no walk between
  /// there is no change card to offer it on, so this card does, under the
  /// name of the station it is about.
  final VoidCallback? onBackup;

  const LegDetailsWidget({
    super.key,
    required this.leg,
    required this.openStopSheet,
    this.placeName,
    this.onShowOnMap,
    this.previousLeg,
    this.progress = JourneyProgress.never,
    this.onBackup,
  });

  @override
  State<LegDetailsWidget> createState() => _LegDetailsWidgetState();
}

class _LegDetailsWidgetState extends State<LegDetailsWidget> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final isStreet = widget.leg.isStreet;
    final isCancelled = widget.leg.cancelled;
    final color = _legColor(context);
    final point = _point;
    final previous = widget.previousLeg;

    final progress = widget.progress;
    final boarded = progress.hasPassed(widget.leg.startTime);
    // Expanded, this row's line reaches only as far as the first stop; the
    // rest of the leg belongs to the stop rows below it.
    final railEndsAt = _isExpanded && !isStreet
        ? (widget.leg.intermediateStops.firstOrNull?.arrival ??
              widget.leg.endTime)
        : widget.leg.endTime;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SpineRow(
          // The ring is the node: it says what you board here, and the line
          // grows out of its underside in that service's colour.
          node: SpineNode(
            icon: isCancelled ? UiIcons.cancelled : legIcon(widget.leg),
            color: isCancelled
                ? AppColors.destructive
                : boarded
                ? _faded(color)
                : color,
            semanticLabel: [
              getTransitModeName(widget.leg.mode),
              if (isCancelled) 'cancelled',
            ].join(', '),
          ),
          railColor: color,
          railDashed: isStreet,
          railTravelled: progress.fractionBetween(
            widget.leg.startTime,
            railEndsAt,
          ),
          // Everything that got you to this ring is behind you once you are
          // standing at it.
          railAboveTravelled: boarded ? 1 : 0,
          // The leg owns the line from its own ring down to the next one; the
          // stretch above the ring belongs to whatever arrived here.
          aboveAnchor: point.showsArrival ? kSpineNameLineHeight : 0,
          railTopInset:
              (point.showsArrival ? kSpineNameLineHeight : 0) +
              JourneyMetrics.ring,
          railAboveColor: previous == null
              ? null
              : _spineColor(context, previous),
          railAboveDashed: previous != null && previous.isStreet,
          firstLineHeight: kSpineNameLineHeight,
          time: SpineTimes(
            point: point,
            arrivalLost: previous?.cancelled ?? false,
            departureLost: isCancelled,
          ),
          meta: _buildMeta(context, isStreet: isStreet, point: point),
          body: _buildBody(point: point),
          footer: _buildFooter(context, isStreet: isStreet),
          // A street leg has no stops to unfold, so its tap is free for the
          // map; a transit leg's tap unfolds the stops it calls at.
          onTap: isStreet
              ? widget.onShowOnMap
              : () => setState(() => _isExpanded = !_isExpanded),
        ),
        if (_isExpanded && !isStreet) ..._buildStopRows(color),
      ],
    );
  }

  Color _legColor(BuildContext context) => _spineColor(context, widget.leg);

  /// A marker for somewhere already reached, in the same wash as the line
  /// behind the traveller.
  ///
  /// A stop row's line is drawn from the row's top, which is a little above
  /// its dot, so the fade there is a marker's height out for as long as you
  /// stand at that stop. A leg row is exact — its line starts at the ring.
  static Color _faded(Color color) =>
      color.withValues(alpha: color.a * kTravelledOpacity);

  /// When this leg leaves, and when the one before it got in.
  ///
  /// A node is shared between the leg arriving at it and the leg leaving it.
  /// Where the two differ you waited there, so both are printed.
  SpinePoint get _point => SpinePoint(
    arrival: widget.previousLeg?.endTime,
    scheduledArrival: widget.previousLeg?.scheduledEndTime,
    arrivalIsLive: widget.previousLeg?.realTime ?? false,
    departure: widget.leg.startTime,
    scheduledDeparture: widget.leg.scheduledStartTime,
    departureIsLive: widget.leg.realTime,
  );

  /// The right-hand column: the platforms, laid out to mirror the times, or
  /// the way to the map on a leg that has no platform to give.
  Widget? _buildMeta(
    BuildContext context, {
    required bool isStreet,
    required SpinePoint point,
  }) {
    if (isStreet) {
      // The whole row has always opened the map; nothing said so.
      if (widget.onShowOnMap == null) return null;
      return Semantics(
        button: true,
        label: 'Show this leg on the map',
        child: Icon(UiIcons.map, size: 16, color: AppColors.accentOf(context)),
      );
    }
    return SpineTracks(
      arrival: widget.previousLeg?.toTrack,
      departure: widget.leg.fromTrack,
      // Only for the modes that run to numbered platforms: an absent one
      // there is a gap in the data rather than a mode that simply has none,
      // and a permanent dash on every tram would say nothing.
      placeholderForDeparture: _expectsATrack,
      reserveAbove: point.showsArrival,
    );
  }

  Widget _buildBody({required SpinePoint point}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.openStopSheet(
            stopId: widget.leg.fromStopId,
            stopName: widget.leg.fromName,
            referenceTime: widget.leg.startTime,
          ),
          child: Text(
            widget.placeName ?? widget.leg.fromName,
            style: kSpineNameStyle.copyWith(color: AppColors.black),
            overflow: TextOverflow.ellipsis,
            maxLines: 2,
          ),
        ),
        if (buildSpineDelay(point) case final delay?) delay,
        if (widget.onBackup case final onTap?)
          SpineLink.backup(onTap: onTap)
        else
          const SizedBox(height: 6),
      ],
    );
  }

  /// What is taken from here and where it goes, with how long that is under
  /// it. Its own line across the full width, clear of the platform beside
  /// the station's name, so a long destination has room.
  Widget _buildService() {
    final subtitle = _buildSubtitle();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // A fixed margin after the line number, or on a line of its own where
        // it does not fit beside it: which way the ride goes is never cut.
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _buildTitleWidget(),
            if (subtitle != null)
              Text(
                subtitle,
                style: AppText.body,
                overflow: TextOverflow.ellipsis,
                maxLines: 2,
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          _buildNoteLine(),
          style: AppText.footnote,
          overflow: TextOverflow.ellipsis,
          maxLines: 2,
        ),
      ],
    );
  }

  /// Below the body and the platform column both, so the notices span the
  /// full width on a ride just as on a walk.
  Widget _buildFooter(BuildContext context, {required bool isStreet}) {
    final notices = legNotices(widget.leg);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildService(),
        // A walk has nothing to unfold, so it can hold nothing back.
        if (isStreet || _isExpanded)
          LegNoticeStack(notices)
        else
          LegNoticeStack.folded(notices),
        if (!isStreet) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                _isExpanded ? 'Hide stops' : 'Show stops',
                style: TextFormats.footnote.copyWith(
                  color: AppColors.accentOf(context),
                ),
              ),
              const SizedBox(width: 2),
              Icon(
                _isExpanded ? UiIcons.collapse : UiIcons.expand,
                size: 14,
                color: AppColors.accentOf(context),
              ),
            ],
          ),
        ],
        if (_isExpanded) ...[
          const SizedBox(height: 8),
          _buildMetadataSection(),
        ],
        const SizedBox(height: 14),
      ],
    );
  }

  /// The quiet line under the service: how long, how far, how many stops, and
  /// once the leg is open, which class of vehicle it is.
  String _buildNoteLine() {
    final parts = <String>[formatDuration(widget.leg.duration)];

    if (_isExpanded) parts.add(getTransitModeName(widget.leg.mode));

    final distance = widget.leg.distance;
    if (distance != null && distance > 0) {
      parts.add(formatDistanceKm(distance));
    }

    final stops = widget.leg.intermediateStops.length;
    if (stops > 0) parts.add('$stops ${stops == 1 ? 'stop' : 'stops'}');

    return parts.join(' · ');
  }

  /// The line beside the service badge.
  ///
  /// Where it is going is what you check you are on the right one by. The
  /// class of vehicle rarely changes what you do, so it waits in the note
  /// line until the leg is opened.
  String? _buildSubtitle() {
    final headsign = widget.leg.headsign?.trim();
    if (headsign != null && headsign.isNotEmpty) return headsign;
    if (widget.leg.isStreet) return null;
    return null;
  }

  bool get _expectsATrack =>
      TransitMode.fromWire(widget.leg.mode)?.runsToNumberedPlatforms ?? false;

  /// The stops the service calls at, dropped onto the line it already has.
  ///
  /// They are minor dots rather than rings: you change nothing there, so they
  /// must not compete with the nodes, which mark the places you act at. The
  /// leg's own first stop is not repeated — it is the ring above.
  List<Widget> _buildStopRows(Color color) {
    final stops = <_TimelineStop>[];

    for (final stop in widget.leg.intermediateStops) {
      stops.add(
        _TimelineStop(
          name: stop.name,
          stopId: stop.stopId,
          track: stop.track,
          arrival: stop.arrival,
          departure: stop.departure,
          scheduledArrival: stop.scheduledArrival,
          scheduledDeparture: stop.scheduledDeparture,
          cancelled: stop.cancelled,
        ),
      );
    }

    return [
      for (final (index, stop) in stops.indexed)
        if (SpinePoint(
              arrival: stop.arrival,
              scheduledArrival: stop.scheduledArrival,
              departure: stop.departure,
              scheduledDeparture: stop.scheduledDeparture,
              arrivalIsLive: widget.leg.realTime,
              departureIsLive: widget.leg.realTime,
            )
            case final point)
          SpineRow(
            node: SpineDot(
              color: widget.progress.hasPassed(stop.timeAtStop)
                  ? _faded(color)
                  : color,
            ),
            nodeCenter: kSpineMinorNodeCenter,
            railColor: color,
            // This dot's line runs to the next one, or off the end of the leg
            // when it is the last stop. Expanded, this is what gives the fade
            // its exact anchors: it lands between the two stops the clock
            // falls between.
            railTravelled: widget.progress.fractionBetween(
              stop.timeAtStop,
              index + 1 < stops.length
                  ? (stops[index + 1].arrival ?? stops[index + 1].departure)
                  : widget.leg.endTime,
            ),
            // A stop waited at reserves room for its arrival the same way a
            // leg's node does; the line through that room is this leg's, so
            // no separate colour is needed above it.
            aboveAnchor: point.showsArrival ? kSpineStopLineHeight : 0,
            firstLineHeight: kSpineStopLineHeight,
            time: SpineTimes(
              point: point,
              compact: true,
              arrivalLost: stop.cancelled || widget.leg.cancelled,
              departureLost: stop.cancelled || widget.leg.cancelled,
            ),
            meta: SpineTracks(
              departure: stop.track,
              reserveAbove: point.showsArrival,
              compact: true,
            ),
            body: _buildStopBody(stop, point),
            onTap: stop.stopId == null
                ? null
                : () => widget.openStopSheet(
                    stopId: stop.stopId,
                    stopName: stop.name,
                    referenceTime: stop.timeAtStop ?? widget.leg.startTime,
                  ),
          ),
    ];
  }

  Widget _buildStopBody(_TimelineStop stop, SpinePoint point) {
    return Padding(
      // Roomy enough that a stop's arrival and departure read as belonging to
      // the name above them rather than to the stop below.
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            stop.name,
            style: kSpineStopStyle.copyWith(color: AppColors.black),
            overflow: TextOverflow.ellipsis,
            maxLines: 2,
          ),
          if (buildSpineDelay(point, compact: true) case final delay?) delay,
          if (stop.cancelled) ...[
            const SizedBox(height: 2),
            Text(
              'CANCELLED',
              style: TextFormats.caption.copyWith(color: AppColors.cancelled),
            ),
          ],
          GtfsFieldsRow(fields: {'stop': stop.stopId}),
        ],
      ),
    );
  }

  Widget _buildMetadataSection() {
    final metadata = <Widget>[];

    // No cancelled or delayed chips: a cancellation is a notice above, and a
    // delay is already the red time and the grey minutes beside the station.

    // No track chip: the departure platform now sits on the card's own row
    // and again against the first stop of the timeline, so a chip here would
    // be the third copy of one number.

    if (widget.leg.realTime) {
      metadata.add(const InfoChip(icon: UiIcons.live, label: 'Real-time'));
    }

    if (widget.leg.distance != null && widget.leg.distance! > 0) {
      metadata.add(
        InfoChip(
          icon: UiIcons.distance,
          label: formatDistanceKm(widget.leg.distance!),
        ),
      );
    }

    if (widget.leg.agencyName != null) {
      metadata.add(
        InfoChip(icon: UiIcons.operator, label: widget.leg.agencyName!),
      );
    }

    if (widget.leg.routeLongName != null &&
        widget.leg.routeLongName!.isNotEmpty) {
      metadata.add(
        InfoChip(icon: UiIcons.lineName, label: widget.leg.routeLongName!),
      );
    }

    if (widget.leg.interlineWithPreviousLeg) {
      metadata.add(
        const InfoChip(icon: UiIcons.staysSeated, label: 'Interlined'),
      );
    }

    final gtfsFields = GtfsFieldsRow(
      fields: {
        'trip': widget.leg.tripId,
        'from stop': widget.leg.fromStopId,
        'to stop': widget.leg.toStopId,
      },
    );

    if (metadata.isEmpty) return gtfsFields;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(spacing: 8, runSpacing: 8, children: metadata),
        gtfsFields,
      ],
    );
  }

  Widget _buildTitleWidget() {
    if (widget.leg.displayName != null) {
      final label = widget.leg.displayName!.isNotEmpty
          ? widget.leg.displayName!
          : getTransitModeName(widget.leg.mode);
      const padding = EdgeInsets.symmetric(horizontal: 8, vertical: 4);
      const format = TextFormats.calloutMedium;
      final routeColor = lineColor(widget.leg.routeColor);
      final isWalkLeg = widget.leg.mode == 'WALK';
      final bg = routeColor ?? (isWalkLeg ? null : AppColors.accentOf(context));
      final txt = routeColor != null
          ? onLineColor(routeColor, widget.leg.routeTextColor)
          : (!isWalkLeg ? AppColors.onFill : AppColors.black);
      // Sized to its own text. An Align here would take the whole of the
      // width the Row offered it, which put every leg's end station at the
      // same x instead of a fixed margin after its own line number.
      final badge = widget.leg.cancelled
          ? RouteBadgePill.cancelled(
              label: label,
              padding: padding,
              format: format,
            )
          : RouteBadgePill(
              label: label,
              background: bg ?? const Color(0x00000000),
              foreground: txt,
              padding: padding,
              format: format,
            );
      if (isWalkLeg || !widget.leg.isRide) return badge;
      return GestureDetector(
        onTap: () {
          context.open(ConnectionInfoScreen.ofRide(widget.leg));
        },
        child: badge,
      );
    }
    return Text(
      getTransitModeName(widget.leg.mode),
      style: TextFormats.callout.copyWith(color: AppColors.black),
      overflow: TextOverflow.ellipsis,
      maxLines: 1,
    );
  }
}

/// Getting between two services, as its own stretch of the line.
///
/// Neutral and dotted, because a change belongs to no line: you are on foot
/// between two operators' services. What a rider needs here is how long they
/// have and which platform to end up on, so both lead.
class TransferLegCard extends StatelessWidget {
  final Leg leg;
  final OpenStopSheet openStopSheet;

  /// A change is a walk between platforms; where it goes is the question.
  final VoidCallback? onShowOnMap;

  /// The journey graph fixed up to the ride arriving here, for the other
  /// ways on from this change.
  final VoidCallback? onBackup;

  /// The leg that arrives at this change. See [LegDetailsWidget.previousLeg].
  final Leg? previousLeg;

  /// What is known about whether this change can be made. Null on a change
  /// nobody is reporting on, which is most of them.
  final Changeover? changeover;

  /// See [LegDetailsWidget.progress].
  final JourneyProgress progress;

  /// The clock a missed change is told against: once the ride on has left,
  /// it was missed, not likely to be.
  final DateTime? now;

  const TransferLegCard({
    super.key,
    required this.leg,
    required this.openStopSheet,
    this.onShowOnMap,
    this.onBackup,
    this.previousLeg,
    this.changeover,
    this.progress = JourneyProgress.never,
    this.now,
  });

  @override
  Widget build(BuildContext context) {
    // Both sides of this node come off the transfer leg's own `from` place,
    // which MOTIS fills with the arriving service's real times as well as the
    // walk's. The leg's `startTime` carries none of that — it is a walk, and
    // a walk is never late — so reading the arrival from it was how a train
    // ten minutes down came out looking punctual. It is the same source the
    // intermediate stops read, which is why they were right and this was not.
    final node = leg.from;
    final arrives = node.arrival ?? previousLeg?.endTime;
    final walkStarts = node.departure ?? leg.startTime;
    final point = SpinePoint(
      arrival: arrives,
      scheduledArrival: node.scheduledArrival ?? previousLeg?.scheduledEndTime,
      arrivalIsLive: previousLeg?.realTime ?? false,
      // The walk can't start before the train gets in: a late arrival
      // moves it, or the row's times would run backwards.
      departure: arrives != null && walkStarts.isBefore(arrives)
          ? arrives
          : walkStarts,
      scheduledDeparture: node.scheduledDeparture ?? leg.scheduledStartTime,
      departureIsLive: leg.realTime,
    );
    final notices = legNotices(leg, changeover: changeover, now: now);

    final missed = changeover?.isMissed ?? false;
    // A change you cannot make is told by its notice alone. Painting the
    // node and the walk red as well made the whole stretch shout, and the red
    // notice is already found while scrolling. It still never fades as
    // passed: it is a warning rather than a piece of the route.
    final arrived = !missed && progress.hasPassed(point.departure?.shown);

    return SpineRow(
      node: SpineNode(
        icon: UiIcons.changes,
        color: arrived
            ? kStreetLegColor.withValues(
                alpha: kStreetLegColor.a * kTravelledOpacity,
              )
            : kStreetLegColor,
        semanticLabel: !missed
            ? 'Change'
            : now != null && changeover!.hasLeftBy(now!)
            ? 'Change you most likely missed'
            : 'Change you’ll likely miss',
      ),
      railColor: kStreetLegColor,
      railDashed: true,
      railTravelled: missed
          ? 0
          : progress.fractionBetween(point.departure?.shown, leg.endTime),
      railAboveTravelled: arrived ? 1 : 0,
      aboveAnchor: point.showsArrival ? kSpineNameLineHeight : 0,
      railTopInset:
          (point.showsArrival ? kSpineNameLineHeight : 0) + JourneyMetrics.ring,
      railAboveColor: previousLeg == null
          ? null
          : _spineColor(context, previousLeg!),
      railAboveDashed: previousLeg != null && previousLeg!.isStreet,
      firstLineHeight: kSpineNameLineHeight,
      // The walk is timed from the arrival, so without that ride it has none.
      time: SpineTimes(
        point: point,
        arrivalLost: previousLeg?.cancelled ?? false,
        departureLost: previousLeg?.cancelled ?? false,
      ),
      meta: _actions(context),
      onTap: onShowOnMap,
      footer: Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: LegNoticeStack(notices),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => openStopSheet(
              stopId: leg.fromStopId,
              stopName: leg.fromName,
              referenceTime: leg.startTime,
            ),
            child: Text(
              leg.fromName,
              style: kSpineNameStyle.copyWith(color: AppColors.black),
              overflow: TextOverflow.ellipsis,
              maxLines: 2,
            ),
          ),
          if (buildSpineDelay(point) case final delay?) delay,
          // Under the station's name, as on a change with no walk: the same
          // place on every change, whatever follows it.
          if (onBackup case final onTap?)
            SpineLink.backup(onTap: onTap)
          else
            const SizedBox(height: 6),
          Text(
            switch (_timeToChange) {
              final time? => 'Change · ${formatDuration(time.inSeconds)}',
              // Missed: no time to give, and the notice says so.
              null => 'Change',
            },
            style: TextFormats.body.copyWith(
              color: AppColors.black.withValues(alpha: 0.75),
            ),
          ),
          if (_platforms() case final platforms?) ...[
            const SizedBox(height: 3),
            Text(platforms, style: AppText.footnote),
          ],
          const SizedBox(height: 3),
          Text(_walk(), style: AppText.footnote),
        ],
      ),
    );
  }

  /// The map, alone on the right edge every leg's map icon keeps; the row's
  /// own tap is the map as well. The way on lives in the text column instead
  /// ([SpineLink]): stacked over the map, a small fork kept getting the
  /// map's taps.
  Widget? _actions(BuildContext context) {
    if (onShowOnMap == null) return null;
    return Semantics(
      button: true,
      label: 'Show this change on the map',
      child: Icon(UiIcons.map, size: 16, color: AppColors.accentOf(context)),
    );
  }

  /// What the rider has to make the change: from getting in to the next
  /// ride leaving, live where known; null when it leaves first. Without a
  /// next ride, the walk.
  Duration? get _timeToChange {
    final gap = changeover?.gap;
    if (gap == null || changeover?.departing == null) {
      return Duration(seconds: leg.duration);
    }
    return gap.isNegative ? null : gap;
  }

  /// The walk itself: how long, and how far when the planner says.
  String _walk() {
    final minutes = formatDuration(leg.duration);
    final metres = leg.distance;
    if (metres == null || metres <= 0) return '$minutes walk';
    return '$minutes walk · ${formatDistanceKm(metres)}';
  }

  /// Which platform to leave and which to end up on — the one thing a change
  /// is actually about, and only worth a line when the feed knows it.
  String? _platforms() {
    final from = leg.fromTrack?.trim();
    final to = leg.toTrack?.trim();
    final hasFrom = from != null && from.isNotEmpty;
    final hasTo = to != null && to.isNotEmpty;
    // "to", not an arrow: as the at-risk notice words it, and in every
    // font.
    if (hasFrom && hasTo && from == to) return 'Stays on Track $to';
    if (hasFrom && hasTo) return 'Track $from to Track $to';
    if (hasTo) return 'To Track $to';
    if (hasFrom) return 'From Track $from';
    return null;
  }
}

/// Opens the trip in the Mesh: every plan of it side by side, or the one
/// journey there is, to look round for other ways.
class TripMeshButton extends StatelessWidget {
  const TripMeshButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'View the whole trip in the Mesh',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(
            UiIcons.mesh,
            size: 20,
            color: AppColors.accentOf(context),
          ),
        ),
      ),
    );
  }
}

/// A link under a station's name on the timeline, styled like "Show stops",
/// with a full-height target of its own in the text column, so the map keeps
/// the row's right edge.
///
/// "Backup from here" at a change: a way on if this one fails. Under the
/// change station's name, on a change with a walk and one without alike: at
/// a ride's foot it read as belonging to the ride. It used to be a 16 px
/// fork stacked over the map icon, and riders kept hitting the map.
class SpineLink extends StatelessWidget {
  /// Not "Other ways to <destination>": this keeps the journey up to the
  /// change and finds a way on from it, which "from here" says.
  const SpineLink.backup({super.key, required this.onTap})
    : label = 'Backup from here',
      semanticLabel = 'Backup from here: other ways on from this change';

  final VoidCallback onTap;
  final String label;
  final String semanticLabel;

  /// Touch target height, with the text in its middle: as much room above
  /// it as below, between the station's name and the line badge.
  static const double _target = 32;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    return GestureDetector(
      // Opaque, so a tap beside the words doesn't fall through to the row,
      // whose tap is the map.
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Semantics(
        button: true,
        label: semanticLabel,
        excludeSemantics: true,
        child: Container(
          constraints: const BoxConstraints(minHeight: _target),
          alignment: Alignment.centerLeft,
          child: Row(
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextFormats.footnote.copyWith(color: accent),
                ),
              ),
              const SizedBox(width: 2),
              Icon(UiIcons.next, size: 14, color: accent),
            ],
          ),
        ),
      ),
    );
  }
}

class FinishLegCard extends StatelessWidget {
  final Leg leg;

  /// What the end is called: the planner's name for a coordinate is "END".
  final String name;
  final DateTime arrivalTime;
  final int totalDuration;
  final OpenStopSheet openStopSheet;

  /// See [LegDetailsWidget.progress].
  final JourneyProgress progress;

  /// Whether a [TripEndStep.after] follows, which the line runs on to.
  final bool goesFurther;

  const FinishLegCard({
    super.key,
    required this.leg,
    required this.name,
    required this.arrivalTime,
    required this.totalDuration,
    required this.openStopSheet,
    this.progress = JourneyProgress.never,
    this.goesFurther = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = _spineColor(context, leg);
    // The end of the line: once it is behind you the whole journey is.
    final arrived = progress.hasPassed(arrivalTime);

    return SpineRow(
      node: SpineNode(
        icon: UiIcons.destination,
        color: arrived
            ? color.withValues(alpha: color.a * kTravelledOpacity)
            : color,
        filled: true,
        semanticLabel: 'Journey end',
      ),
      // On to the step that would take the trip further, not yet planned.
      railColor: goesFurther ? TripEndStep.fadedOf(context) : null,
      railDashed: true,
      railTopInset: JourneyMetrics.ring,
      firstLineHeight: kSpineNameLineHeight,
      // Nothing departs from the end of the line, so its arrival takes the
      // anchor rather than hanging above one.
      time: SpineTimes(
        point: SpinePoint(
          arrival: arrivalTime,
          scheduledArrival: leg.scheduledEndTime,
          arrivalIsLive: leg.realTime,
        ),
        // On the anchor, where a departure stands.
        departureLost: leg.cancelled,
      ),
      meta: SpineTracks(departure: leg.toTrack, reserveAbove: false),
      onTap: () => openStopSheet(
        stopId: leg.toStopId,
        stopName: leg.toName,
        referenceTime: leg.endTime,
      ),
      body: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name,
              style: kSpineNameStyle.copyWith(color: AppColors.black),
              overflow: TextOverflow.ellipsis,
              maxLines: 2,
            ),
            const SizedBox(height: 4),
            Text(
              'Finish · ${formatDuration(totalDuration)} total',
              style: AppText.footnote,
            ),
          ],
        ),
      ),
    );
  }
}

class _TimelineStop {
  final String name;
  final String? stopId;
  final String? track;
  final bool cancelled;

  /// Both times, kept apart.
  ///
  /// At a stop where the service waits, when it gets in and when it leaves
  /// again are different facts and the second is the one you can still catch.
  /// The first stop has only a departure and the last only an arrival.
  final DateTime? arrival;
  final DateTime? departure;
  final DateTime? scheduledArrival;
  final DateTime? scheduledDeparture;

  _TimelineStop({
    required this.name,
    this.stopId,
    this.track,
    this.cancelled = false,
    this.arrival,
    this.departure,
    this.scheduledArrival,
    this.scheduledDeparture,
  });

  /// The one time that matters at this stop: when the vehicle leaves, or
  /// when it arrives if it never leaves again.
  DateTime? get timeAtStop => departure ?? arrival;
}
