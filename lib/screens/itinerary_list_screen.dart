import 'dart:async';

import 'package:transportia/services/transitous_geocode_service.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:flutter/foundation.dart' show mergeSort;
import 'package:flutter/widgets.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:provider/provider.dart';
import '../theme/ui_icons.dart';
import '../models/trip_group.dart';
import '../models/time_selection.dart';
import '../widgets/custom_card.dart';
import '../widgets/buttons/retry_link.dart';
import '../widgets/date_label.dart';
import '../widgets/empty_state.dart';
import '../models/itinerary.dart';
import '../models/itinerary_response.dart';
import '../models/my_location.dart';
import '../models/results_view.dart';
import '../models/planner_place.dart';
import '../models/routing_options.dart';
import '../providers/journey_locks_controller.dart';
import '../providers/trip_task.dart';
import '../models/route_field_kind.dart';
import '../models/routing_params.dart';
import '../models/saved_journey.dart';
import '../models/saved_trip.dart';
import '../navigation/back_step.dart';
import '../navigation/tabs.dart';
import '../services/place_zone_service.dart';
import '../services/saved_trips_service.dart';
import '../providers/theme_provider.dart';
import '../services/location_service.dart';
import '../services/journey_graph_service.dart';
import '../services/recent_trips_service.dart';
import '../services/routing_options_service.dart';
import '../services/routing_service.dart';
import '../theme/app_colors.dart';
import '../widgets/custom_app_bar.dart';
import '../utils/still_works.dart';
import '../utils/departure_label.dart';
import '../utils/leg_notices.dart';
import '../utils/duration_formatter.dart';
import '../utils/journey_graph.dart';
import '../utils/journey_starts.dart' show fromPlace;
import '../utils/app_log.dart';
import '../utils/log_caught.dart';
import '../utils/other_day.dart';
import '../utils/arrive_by.dart';
import '../utils/result_marks.dart';
import '../utils/street_leg_limits.dart';
import '../utils/time_utils.dart';
import 'connection_info_screen.dart';
import 'search_card_screen.dart';
import 'itinerary_detail_screen.dart';
import '../widgets/bidirectional_paged_list.dart';
import '../widgets/journey/journey_bars.dart';
import '../widgets/journey/result_mark_icon.dart';
import '../widgets/journey/journey_graph_panel.dart';
import '../widgets/save_trip_button.dart';
import '../widgets/other_day_notice.dart';
import '../widgets/skeletons/skeleton_list.dart';
import '../widgets/street_leg_notices.dart';
import '../widgets/too_late_divider.dart';
import '../theme/app_text.dart';
import '../theme/readable_text_scaler.dart';
import '../theme/text_formats.dart';

const String _kLog = 'ItineraryListScreen';

/// How often each result's "departs in" countdown is redrawn. A minute is
/// the resolution the countdown itself is printed at.
const Duration _kDepartsInTick = Duration(minutes: 1);

/// What of a search by arrival is in view from where the late results start,
/// as the list opens there at the usual text size: "Load more", or the marker
/// and the top of the first late one.
const double _kRoomFromTooLate = 96;

class ItineraryListScreen extends StatefulWidget with Screen<Never> {
  /// The search these are the results of, with both ends known.
  ///
  /// Its options are resolved once and reused for every page, so a later
  /// edit to the defaults cannot make the next page a different search from
  /// the first.
  final RoutingParams params;

  /// Where My Location is, when the caller has just found out; looked up
  /// here otherwise.
  final LatLng? here;

  /// The view the results open on; null for the rider's default view, set
  /// in Appearance.
  final ResultsView? initialView;

  /// A journey fixed up to a ride, for the graph to search on from: set
  /// when a change on an itinerary is to be replaced.
  final RideLock? lockedUpTo;

  /// A journey fixed from a ride on, for the graph to find ways to that
  /// ride: set when a trip is to be got to from somewhere before it.
  final RideLock? catching;

  /// The end of [params] that is a trip's own, for a search taking that
  /// trip further: no routing screen holds this search, so a line above
  /// the results opens the search card to change the rest. Null for any
  /// other search.
  final RouteFieldKind? fixedEnd;

  /// The results of searching for [params]. Opened as the start of a
  /// [TripTask], which says what saving one of them means.
  const ItineraryListScreen({
    super.key,
    required this.params,
    this.here,
    this.initialView,
    this.lockedUpTo,
    this.catching,
    this.fixedEnd,
  }) : opening = null,
       assert(
         lockedUpTo == null || catching == null,
         'A ride is locked or caught, not both',
       ),
       plans = null;

  /// The plans of the saved trip [group] side by side in the Mesh, as they
  /// are saved, rather than a search: the whole trip at a glance, and how a
  /// trip whose every plan was just joined on to a further destination or
  /// an earlier start is shown. What is locked there is searched with
  /// [options], null for the stored defaults.
  ///
  /// It opens on the plan [opening], the one the rider comes from; on the first
  /// to leave when null.
  ItineraryListScreen.plansOf(
    TripGroup group, {
    SavedTrip? opening,
    RoutingOptions? options,
    Key? key,
  }) : this._saved(
         group.main,
         [for (final plan in group.asItRuns.plans) plan.itinerary],
         opening: opening == null
             ? null
             : group.asItRuns.counterpartOf(opening)?.itinerary,
         options: options,
         key: key,
       );

  /// [journey] on its own in the Mesh, saved or not: to look round it for
  /// other ways, searched with [options] as in [ItineraryListScreen.plansOf].
  ItineraryListScreen.journey(
    SavedTrip journey, {
    RoutingOptions? options,
    Key? key,
  }) : this._saved(journey, [journey.itinerary], options: options, key: key);

  ItineraryListScreen._saved(
    SavedTrip main,
    List<Itinerary> this.plans, {
    this.opening,
    RoutingOptions? options,
    super.key,
  }) : params = RoutingParams(
         from: _startOf(main),
         to: _endOf(main),
         time: main.timeSelection,
         options: options,
       ),
       here = null,
       initialView = ResultsView.graph,
       lockedUpTo = null,
       catching = null,
       fixedEnd = null;

  /// Shown instead of a search's results: a saved trip's plans. Null for a
  /// search.
  final List<Itinerary>? plans;

  /// The one of [plans] the Mesh opens on; null for the first.
  final Itinerary? opening;

  /// Where [trip] was searched from, by its stop where that was one.
  static TransitousLocationSuggestion _startOf(SavedTrip trip) =>
      TransitousLocationSuggestion(
        id: 'saved-from-${trip.id}',
        stopId: trip.fromStopId,
        name: trip.fromName,
        lat: trip.fromLat,
        lon: trip.fromLon,
        tz: trip.departureTz,
        type: trip.fromStopId == null ? 'PLACE' : 'STOP',
      );

  static TransitousLocationSuggestion _endOf(SavedTrip trip) =>
      TransitousLocationSuggestion(
        id: 'saved-to-${trip.id}',
        stopId: trip.toStopId,
        name: trip.toName,
        lat: trip.toLat,
        lon: trip.toLon,
        tz: trip.arrivalTz,
        type: trip.toStopId == null ? 'PLACE' : 'STOP',
      );

  /// The way out when a plan of [group] breaks, as a link's words and
  /// action: before the trip is near, the trip searched again at its time;
  /// once near or under way, from where the rider is. Saves from either go
  /// into the trip.
  ///
  /// The link may stand for a while before it is tapped, and be tapped again:
  /// each tap reads [clock] anew and is a task of its own.
  static ({String label, VoidCallback onTap}) recoveryFor(
    BuildContext context,
    TripGroup group,
    DateTime Function() clock,
  ) => waysOutOf(context, group.main, clock, task: () => AddPlan.to(group.id));

  /// [recoveryFor] a journey of one plan, [main]; saves go where the [task] of
  /// that tap says.
  static ({String label, VoidCallback onTap}) waysOutOf(
    BuildContext context,
    SavedTrip main,
    DateTime Function() clock, {
    required TripTask Function() task,
  }) {
    if (recoversFromHere(main.departureTime, clock())) {
      return (
        label: 'Other ways from where you are',
        onTap: () => unawaited(
          searchOverRouting(
            context,
            RoutingParams(
              from: myLocationSuggestion,
              to: _endOf(main),
              time: TimeSelection(dateTime: clock(), isArriveBy: false),
            ),
            task: task(),
          ),
        ),
      );
    }
    return (
      label: 'Search this trip again',
      onTap: () => unawaited(
        searchAgain(context, main, time: main.timeSelection, task: task()),
      ),
    );
  }

  /// Searches [trip] again at [time], as [searchOverRouting] does.
  static Future<void> searchAgain(
    BuildContext context,
    SavedTrip trip, {
    required TimeSelection time,
    TripTask? task,
  }) => searchOverRouting(
    context,
    RoutingParams(from: _startOf(trip), to: _endOf(trip), time: time),
    task: task,
  );

  /// Shows results for a search the routing screen did not make, with the
  /// routing screen underneath holding the same search, so back lands where
  /// it can be changed and not on whatever was open before.
  static Future<void> searchOverRouting(
    BuildContext context,
    RoutingParams params, {
    TripTask? task,
  }) async {
    // Resolved once and handed to both, so the fields and the results
    // describe the same search.
    final options = params.options ?? await RoutingOptionsService.load();
    if (!context.mounted) return;
    context.goToTab(
      PlanJourney(
        RoutingParams(
          from: params.from,
          to: params.to,
          time: params.time,
          options: options,
        ),
        task: task,
        search: true,
      ),
    );
  }

  @override
  State<ItineraryListScreen> createState() => _ItineraryListScreenState();
}

/// One search's results as loaded so far, and the cursors to more.
class _Pages {
  _Pages(ItineraryResponse response)
    : items = [...response.itineraries],
      next = response.nextPageCursor,
      previous = response.previousPageCursor;

  /// [items] with nothing before or after them.
  _Pages.fixed(List<Itinerary> items) : items = [...items];

  final List<Itinerary> items;

  /// Where the first page starts inside [items]: earlier pages go above it.
  int centerIndex = 0;
  String? next;
  String? previous;

  void addLater(ItineraryResponse page) {
    items.addAll(page.itineraries);
    next = page.nextPageCursor;
    previous ??= page.previousPageCursor;
  }

  void addEarlier(ItineraryResponse page) {
    items.insertAll(0, page.itineraries);
    centerIndex += page.itineraries.length;
    previous = page.previousPageCursor;
  }
}

class _ItineraryListScreenState extends State<ItineraryListScreen> {
  /// The search with the rider's own limits.
  _Pages? _own;

  /// The search with [kWiderStreetLegLimit] at both ends: run beside [_own]
  /// when the rider asked for it, and after it whenever [_own] finds no
  /// transit at all. Null when it did not run or failed.
  _Pages? _wider;

  /// [_own] found nothing to ride, so [_wider] is listed in its place.
  bool _widerInstead = false;

  /// The rider tapped Show on the faster routes.
  bool _showFaster = false;

  /// The warning floating over the graph was closed.
  bool _graphNoticeDismissed = false;

  /// What is listed, worked out again by [_refreshShown] whenever a search
  /// answers, and kept in between so the graph can tell when it changed.
  List<Itinerary> _shown = const [];

  /// Where the list is anchored: where the first page starts, or, in a
  /// search by arrival, the first result too late.
  int _shownCenter = 0;

  /// The routes from [_wider] that beat the rider's own, see
  /// [fasterBeyondLimits]. Empty when [_widerInstead].
  List<Itinerary> _faster = const [];

  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _isLoadingPrevious = false;

  /// The ends of the search, once My Location is looked up.
  PlannerPlace? _from;
  PlannerPlace? _to;
  RoutingOptions? _options;
  late final ScrollController _scrollController;
  bool _appliedInitialPreviousOffset = false;
  late ResultsView _view;

  /// Whether the Mesh has been shown: from then on it stays in place behind
  /// the list, with its selected journey, zoom and scroll.
  bool _meshOpened = false;

  /// The clock the marks go by: a result that has left loses its own.
  DateTime _now = DateTime.now();
  late final Timer _clock;

  /// What saving one of these results means, for them and the detail
  /// screens they open.
  TripTask? get _task => context.task<TripTask>();

  /// Whether this is the Mesh of a trip, to look at or to change: its
  /// plans, or the trip fixed while looking for other ways on from it or to
  /// it. A list would say nothing about the trip, so there is none.
  bool get _isOfATrip =>
      widget.plans != null ||
      widget.lockedUpTo != null ||
      widget.catching != null;

  /// What is locked, shared by the list and the graph.
  late final JourneyLocksController _locks = JourneyLocksController(
    query: _query,
    initialLock: _endsGiven ? widget.lockedUpTo : null,
    initialCatch: _endsGiven ? widget.catching : null,
  )..addListener(_locksChanged);
  static const Key _centerKey = ValueKey('itineraries-center');

  /// The list of the search's own results, and that of what a lock found.
  /// Told apart, so that one does not take over how far the other was
  /// scrolled.
  static const Key _ownListKey = ValueKey('own-results');
  static const Key _lockedListKey = ValueKey('locked-results');

  /// Which of the two the list shows; null while a lock has no results.
  Key? get _listKey => !_locks.isLocked
      ? _ownListKey
      : _locks.resultsKeepLocks
      ? _lockedListKey
      : null;

  /// [_listKey] when the locks last changed.
  Key? _lastListKey = _ownListKey;

  /// Breathing room under the last result.
  static const double _kListBottomSpacing = 16.0;

  /// The time the results are to arrive by, for a search by arrival with a
  /// time set; null for any other.
  ///
  /// Null for a trip's plans, which nobody searched for just now, and for
  /// ways to a trip's first ride: those are searched to be there by when it
  /// leaves, and shown with the trip after it.
  DateTime? get _arriveBy {
    final time = widget.params.time;
    if (widget.plans != null || widget.catching != null) return null;
    return time.isArriveBy && !time.isNow ? time.dateTime : null;
  }

  /// The search that is listed, and so the one the list pages.
  _Pages? get _listed => _widerInstead ? _wider : _own;

  StreetLegLimits get _limits =>
      StreetLegLimits.of(_options ?? RoutingOptions.defaults);

  @override
  void initState() {
    super.initState();
    _view = _isOfATrip
        ? ResultsView.graph
        : widget.initialView ??
              context.read<ThemeProvider>().defaultResultsView;
    _meshOpened = _view == ResultsView.graph;
    _scrollController = ScrollController();
    _clock = Timer.periodic(_kDepartsInTick, (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    SavedTripsService.savedTripsListenable.addListener(_adoptTrip);
    _loadInitial();
  }

  @override
  void dispose() {
    _clock.cancel();
    _scrollController.dispose();
    _locks.dispose();
    SavedTripsService.savedTripsListenable.removeListener(_adoptTrip);
    super.dispose();
  }

  /// Results that show a plan of exactly one saved trip save into it.
  void _adoptTrip() => _task?.adoptFromResults(
    _shown,
    SavedTripsService.savedTripsListenable.value,
  );

  void _locksChanged() {
    setState(() {});
    final key = _listKey;
    if (key == _lastListKey) return;
    _lastListKey = key;
    // Another list takes the place of the one shown.
    if (key != null && _view == ResultsView.list) _seePrevious();
  }

  /// Whether the search's ends are known before anything is looked up:
  /// neither is My Location, or the caller said where that is. A journey
  /// fixed in advance searches at once then, and otherwise once it is
  /// found ([_fixJourney]).
  bool get _endsGiven {
    final params = widget.params;
    return widget.here != null ||
        !(params.from.isMyLocation || params.to.isMyLocation);
  }

  /// Fixes the journey given in advance, once [_endsGiven] was not.
  void _fixJourney() {
    if (widget.lockedUpTo case final lock?) {
      _locks.openOn(lock);
    } else if (widget.catching case final target?) {
      _locks.openOn(target, isCatch: true);
    }
  }

  /// This search, for the locks to search again: its ends as looked up
  /// once the first page loads, and until then as given (see
  /// [_endsGiven]).
  JourneyQuery _query() {
    final params = widget.params;
    return JourneyQuery(
      from: _from ?? _plannerPlace(params.from!, widget.here),
      to: _to ?? _plannerPlace(params.to!, widget.here),
      time: params.time,
      options: _options ?? params.options,
    );
  }

  Future<ItineraryResponse> _search({String? cursor, bool wider = false}) =>
      RoutingService.findRoutesPaginated(
        from: _from!,
        to: _to!,
        timeSelection: widget.params.time,
        options: _options,
        pageCursor: cursor,
        streetLegFloor: wider ? kWiderStreetLegLimit : null,
      );

  /// The wider search, or null when it fails: it only ever adds to what the
  /// rider's own search shows, so its failure is no reason to show nothing.
  Future<ItineraryResponse?> _searchWider({String? cursor}) async {
    try {
      return await _search(cursor: cursor, wider: true);
    } catch (e, stackTrace) {
      logCaught(e, stackTrace, name: _kLog, context: 'wider street-leg search');
      return null;
    }
  }

  /// Whether any of [routes] rides something: walking or cycling the whole
  /// way is offered beside transit, never instead of it.
  static bool _hasTransit(List<Itinerary> routes) =>
      routes.any((route) => !route.isDirect);

  Future<void> _loadInitial() async {
    setState(() => _isLoading = true);
    try {
      final params = widget.params;
      final from = params.from!;
      final to = params.to!;
      final here = from.isMyLocation || to.isMyLocation
          ? widget.here ?? await _whereIAm()
          : null;
      _from = _plannerPlace(from, here);
      _to = _plannerPlace(to, here);
      if (!_endsGiven) _fixJourney();
      final options = params.options ?? await RoutingOptionsService.load();
      _options = options;
      if (widget.plans case final plans?) {
        if (!mounted) return;
        setState(() {
          _own = _Pages.fixed(plans);
          _isLoading = false;
          _refreshShown();
        });
        return;
      }
      final canWiden = _limits.canWiden;
      // Started at once, beside the rider's own, when they asked for it.
      final alongside = canWiden && options.lookFurtherForFasterRoutes
          ? _searchWider()
          : null;
      final own = await _search();
      _rememberZones(own);
      // The rider can go back before the planner answers.
      if (!mounted) return;
      if (!_hasTransit(own.itineraries) && canWiden) {
        // Nothing within the limits: the wider search's routes are shown
        // instead, so the skeleton stays until they come.
        final wider = await (alongside ?? _searchWider());
        if (!mounted) return;
        final widerInstead = wider != null && _hasTransit(wider.itineraries);
        AppLog.info(
          _kLog,
          'No transit within the limits; wider search '
          '${widerInstead ? 'shown instead' : 'found none either'}',
        );
        setState(() {
          _own = _Pages(own);
          _wider = wider == null ? null : _Pages(wider);
          _widerInstead = widerInstead;
          _isLoading = false;
          _refreshShown();
        });
        _maybeApplyInitialPreviousOffset();
        return;
      }
      setState(() {
        _own = _Pages(own);
        _isLoading = false;
        _refreshShown();
      });
      _maybeApplyInitialPreviousOffset();
      final wider = await alongside;
      if (!mounted || wider == null) return;
      setState(() {
        _wider = _Pages(wider);
        _refreshShown();
      });
      AppLog.debug(_kLog, '${_faster.length} faster route(s) beyond limits');
    } catch (e, stackTrace) {
      // The rider sees no routes and the error state.
      AppLog.error(
        _kLog,
        'Route search failed',
        error: e,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  /// Gives the ends of the search the time zones the planner says they are in,
  /// where the recents or favourites they were picked from have none.
  void _rememberZones(ItineraryResponse found) {
    final journey = found.itineraries.firstOrNull;
    if (journey == null) return;
    for (final (place, tz) in [
      (widget.params.from, journey.startTz),
      (widget.params.to, journey.endTz),
    ]) {
      if (place == null || tz == null) continue;
      if (!PlaceZoneService.isUnknown(place)) continue;
      unawaited(PlaceZoneService.remember(place, tz));
    }
  }

  /// [place] as the planner is asked for it: My Location as the point
  /// [here], a stop by its id, anywhere else as its point.
  static PlannerPlace _plannerPlace(
    TransitousLocationSuggestion place,
    LatLng? here,
  ) => place.isMyLocation
      ? PlannerPlace.at(here!.latitude, here.longitude)
      : PlannerPlace.ofSuggestion(place);

  static Future<LatLng> _whereIAm() async {
    final position = await LocationService.currentPosition();
    return LatLng(position.latitude, position.longitude);
  }

  /// Works out [_shown] and [_faster] from the searches as they stand.
  void _refreshShown() {
    final listed = _listed;
    final wider = _wider;
    _faster = wider == null || _widerInstead || listed == null
        ? const []
        : fasterBeyondLimits(
            wider: wider.items,
            withinLimits: listed.items,
            limits: _limits,
          );
    if (listed == null) {
      _shown = const [];
      _shownCenter = 0;
      return;
    }
    if (_arriveBy case final by?) {
      final sorted = byArrival([
        ...listed.items,
        if (_showFaster) ..._faster,
      ], by: by);
      _shown = sorted.results;
      _shownCenter = sorted.firstTooLate;
      return;
    }
    if (!_showFaster || _faster.isEmpty) {
      _shown = listed.items;
      _shownCenter = listed.centerIndex;
      return;
    }
    _shown = mergeByDeparture(listed.items, _faster);
    final anchor = listed.centerIndex < listed.items.length
        ? _shown.indexOf(listed.items[listed.centerIndex])
        : _shown.length;
    // Routes added above the first page would sit out of sight, above the
    // top of the list, so the anchor moves up to the first of them.
    final firstAdded = _shown.indexWhere(_faster.contains);
    _shownCenter = firstAdded < anchor ? firstAdded : anchor;
  }

  /// A page more of [_listed], and of [_wider] beside it while it offers
  /// faster routes, so what it offers stays measured against the same span.
  Future<void> _loadPage({required bool later}) async {
    final listed = _listed;
    if (listed == null) return;
    final cursor = later ? listed.next : listed.previous;
    if (cursor == null) return;
    if (later ? _isLoadingMore : _isLoadingPrevious) return;
    setState(() {
      if (later) {
        _isLoadingMore = true;
      } else {
        _isLoadingPrevious = true;
      }
    });
    final wider = _widerInstead ? null : _wider;
    final widerCursor = later ? wider?.next : wider?.previous;
    AppLog.info(
      _kLog,
      'Loading ${later ? 'a later' : 'an earlier'} page'
      '${widerCursor == null ? '' : ', with the wider search'}',
    );
    try {
      final widerPage = widerCursor == null
          ? null
          : _searchWider(cursor: widerCursor);
      final page = await _search(cursor: cursor);
      final extra = await widerPage;
      if (!mounted) return;
      setState(() {
        if (later) {
          listed.addLater(page);
          if (extra != null) wider!.addLater(extra);
        } else {
          listed.addEarlier(page);
          if (extra != null) wider!.addEarlier(extra);
        }
        _refreshShown();
      });
    } catch (e, stackTrace) {
      // The button stays, for another try.
      logCaught(e, stackTrace, name: _kLog, context: 'loading a page');
    } finally {
      if (mounted) {
        setState(() {
          if (later) {
            _isLoadingMore = false;
          } else {
            _isLoadingPrevious = false;
          }
        });
      }
    }
  }

  Future<void> _loadMore() => _loadPage(later: true);

  Future<void> _loadPrevious() => _loadPage(later: false);

  void _maybeApplyInitialPreviousOffset() {
    if (_opensAtTooLate) return;
    if (_appliedInitialPreviousOffset) return;
    if (_listed?.previous == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      scrollToSeePrevious(_scrollController);
      _appliedInitialPreviousOffset = true;
    });
  }

  void _showFasterRoutes() => setState(() {
    _showFaster = true;
    _refreshShown();
  });

  /// Over results that are all for another day than the one searched for, in
  /// the list and the Mesh alike. It cannot be dismissed: missed, the rider
  /// turns up on the wrong day.
  ///
  /// Null when there is a trip on that day, when nothing was searched, and
  /// when something is locked and the search's results are not shown: in the
  /// list from the start, in the Mesh once the lock has its own.
  Widget? _otherDayNotice() {
    if (_isLoading || widget.plans != null || _locks.results != null) {
      return null;
    }
    if (_view == ResultsView.list && _locks.isLocked) return null;
    final asked = widget.params.time;
    final nearest = nearestOnOtherDay(asked, [
      for (final route in _shown)
        // Walking the whole way goes on any day: it is no trip on this one.
        if (!route.isDirect) asked.isArriveBy ? route.endTime : route.startTime,
    ], tz: widget.params.timeTz);
    if (nearest == null) return null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: OtherDayNotice(
        asked: asked,
        nearest: nearest,
        tz: widget.params.timeTz,
      ),
    );
  }

  /// The warning about what is listed, for the top of the list or, with
  /// [onDismiss], floating over the graph. Null when there is nothing to
  /// say, or something is locked and its own results are shown.
  Widget? _streetLegNotice({VoidCallback? onDismiss}) {
    if (_isLoading || _locks.results != null) return null;
    final limits = _limits;
    if (_widerInstead) {
      // The wider search can find routes the rider's own missed even when
      // none of them walks further: the planner sometimes finds no stop
      // close to a point with several. Then there is no limit to warn about.
      final overruns = longestOverruns(_shown, limits);
      if (overruns.isEmpty) return null;
      return OverLimitNotice(
        overruns: overruns,
        routeCount: _shown.length,
        onDismiss: onDismiss,
      );
    }
    if (_showFaster || _faster.isEmpty) return null;
    final fast = _faster.reduce(
      (a, b) => b.endTime.isBefore(a.endTime) ? b : a,
    );
    final beaten = beatenBy(fast, _listed!.items);
    if (beaten == null) return null;
    return FasterRoutesNotice(
      fast: fast,
      beaten: beaten,
      count: _faster.length,
      limits: limits,
      onShow: _showFasterRoutes,
      onDismiss: onDismiss,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    // After the frame: adopting tells the save buttons, which mustn't be
    // rebuilt in the middle of this build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _adoptTrip();
    });
    return BackStep(
      canStepBack: _locks.canLetGo,
      onStepBack: _locks.letGo,
      child: Container(
        color: AppColors.white,
        child: SafeArea(
          child: Column(
            children: [
              CustomAppBar(
                title: widget.plans == null
                    ? 'Search results'
                    : 'Trip Mesh View',
              ),
              if (!_isOfATrip)
                ResultsViewTabs(
                  selected: _view,
                  first: theme.defaultResultsView,
                  onSelect: _showView,
                ),
              if (widget.fixedEnd case final fixed?)
                _SearchLine(
                  params: widget.params,
                  fixed: fixed,
                  onTap: () => unawaited(_changeSearch(fixed)),
                ),
              ?_otherDayNotice(),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (_view == ResultsView.list) _buildList(),
                    if (_meshOpened)
                      Offstage(
                        offstage: _view != ResultsView.graph,
                        child: TickerMode(
                          enabled: _view == ResultsView.graph,
                          child: _buildGraph(),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showView(ResultsView view) {
    if (view == _view) return;
    AppLog.info(_kLog, 'Showing the ${view.name}');
    setState(() {
      _view = view;
      if (view == ResultsView.graph) _meshOpened = true;
    });
    if (view == ResultsView.list) _seePrevious();
  }

  /// Whether the list opens where the late results start, with the best fits
  /// above, instead of at its top. It does so by itself, see
  /// [BidirectionalPagedList.roomFromAnchor].
  bool get _opensAtTooLate => _arriveBy != null;

  double? _roomFromAnchor(BuildContext context) => _opensAtTooLate
      ? _kRoomFromTooLate * textGrowthOf(context, TextFormats.footnote)
      : null;

  /// Opens the list with its "See previous" in view, unless earlier results
  /// are there already: then it opens where the first ones start.
  void _seePrevious() {
    if (_opensAtTooLate) return;
    final center = _locks.isLocked ? _locks.resultsCenter : _shownCenter;
    if (center > 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) scrollToSeePrevious(_scrollController);
    });
  }

  /// The list, under what is locked or the warning about what is listed.
  Widget _buildList() {
    final notice = _locks.isLocked ? null : _streetLegNotice();
    return Column(
      children: [
        if (_locks.isLocked) _LockedJourneyHint(controller: _locks),
        if (notice != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: notice,
          ),
        Expanded(child: _locks.isLocked ? _buildLockedList() : _buildOwnList()),
      ],
    );
  }

  /// What the search found, with nothing locked.
  Widget _buildOwnList() {
    if (_isLoading) return _buildLoadingSkeleton();
    if (_shown.isEmpty) return _buildEmpty();
    return BidirectionalPagedList<Itinerary>(
      key: _ownListKey,
      roomFromAnchor: _roomFromAnchor(context),
      controller: _scrollController,
      centerKey: _centerKey,
      items: _shown,
      centerIndex: _shownCenter,
      itemBuilder: _tileBuilder(_shown),
      headingBuilder: (i) => _dividers(_shown, i, center: _shownCenter),
      hasPrevious: _listed?.previous != null,
      hasNext: _listed?.next != null,
      isLoadingPrevious: _isLoadingPrevious,
      isLoadingNext: _isLoadingMore,
      onLoadPrevious: _loadPrevious,
      onLoadNext: _loadMore,
      trailingExtent: _kListBottomSpacing,
    );
  }

  /// The search card for this search; changed there, the results of the
  /// new search take these ones' place, so back still goes to where the
  /// rider came from.
  Future<void> _changeSearch(RouteFieldKind fixed) async {
    AppLog.info(_kLog, 'Changing the search');
    final changed = await context.open(
      SearchCardScreen(params: widget.params, fixedEnd: fixed),
    );
    if (changed == null || !mounted) return;
    widget.replaceWith(
      context,
      ItineraryListScreen(
        params: changed,
        here: widget.here,
        initialView: _view,
        // The trip being taken further stays fixed; locks set here since
        // were on this search's results.
        lockedUpTo: widget.lockedUpTo,
        catching: widget.catching,
        fixedEnd: fixed,
      ),
      atOnce: true,
    );
  }

  /// Opens a result: the whole of its saved plan where it is saved, else
  /// the journey found.
  void _openItinerary(Itinerary itinerary) {
    // Named as the save button names it, so the recent entry and a saved
    // copy of the same connection share an id.
    unawaited(
      RecentTripsService.record(
        itinerary,
        fromName: widget.params.fromName,
        toName: widget.params.toName,
      ),
    );
    context.open(
      ItineraryDetailScreen.ofResult(
        itinerary,
        fromName: widget.params.fromName,
        toName: widget.params.toName,
        fromLabel: widget.params.from?.name,
        toLabel: widget.params.to?.name,
        fromMyLocation: widget.params.from.isMyLocation,
        options: _options ?? widget.params.options,
      ),
    );
  }

  /// The graph waits for the first page, unless it opens on a journey that
  /// is already fixed: that one it can show, and search on from, at once.
  Widget _buildGraph() {
    if (_locks.results == null) {
      if (_isLoading) return _buildLoadingSkeleton();
      if (_shown.isEmpty) return _buildEmpty();
    }
    return JourneyGraphPanel(
      controller: _locks,
      results: _shown,
      onOpen: _openItinerary,
      markResults: widget.plans == null,
      opening: widget.opening,
      arriveBy: _arriveBy,
      arriveByTz: widget.params.timeTz,
      fromName: widget.params.fromName,
      toName: widget.params.toName,
      onRideDetails: (leg) {
        if (!leg.isRide) return;
        context.open(ConnectionInfoScreen.ofRide(leg));
      },
      onLoadEarlier: _listed?.previous == null ? null : _loadPrevious,
      onLoadLater: _listed?.next == null ? null : _loadMore,
      loadingEarlier: _isLoadingPrevious,
      loadingLater: _isLoadingMore,
      showCopyData: context.select<ThemeProvider, bool>(
        (theme) => theme.showGraphCopyButton,
      ),
      overlay: _graphNoticeDismissed
          ? null
          : _streetLegNotice(
              onDismiss: () => setState(() => _graphNoticeDismissed = true),
            ),
    );
  }

  /// What the locks found, and only that: other results under a card saying
  /// what is locked would be taken for what keeps it. That card says why
  /// when there is nothing to list.
  Widget _buildLockedList() {
    if (_locks.results == null || !_locks.resultsKeepLocks) {
      return _locks.searching
          ? _buildLoadingSkeleton()
          : const SizedBox.shrink();
    }
    // Ways to catch a ride come with the default one first, for the Mesh.
    final found = _locks.catching == null
        ? _locks.results!
        : _byDeparture(_locks.results!);
    final (results: locked, firstTooLate: center) = switch (_arriveBy) {
      final by? => byArrival(found, by: by),
      null => (results: found, firstTooLate: _locks.resultsCenter),
    };
    return BidirectionalPagedList<Itinerary>(
      key: _lockedListKey,
      roomFromAnchor: _roomFromAnchor(context),
      controller: _scrollController,
      centerKey: _centerKey,
      items: locked,
      centerIndex: center,
      itemBuilder: _tileBuilder(locked),
      headingBuilder: (i) => _dividers(locked, i, center: center),
      hasPrevious: _locks.hasEarlier,
      hasNext: _locks.hasLater,
      isLoadingPrevious: _locks.loadingEarlier,
      isLoadingNext: _locks.loadingLater,
      onLoadPrevious: _locks.loadEarlier,
      onLoadNext: _locks.loadLater,
      trailingExtent: _kListBottomSpacing,
    );
  }

  static List<Itinerary> _byDeparture(List<Itinerary> results) {
    final sorted = [...results];
    mergeSort(sorted, compare: (a, b) => a.startTime.compareTo(b.startTime));
    return sorted;
  }

  Widget _buildEmpty() => Center(
    child: EmptyState(
      title: 'No routes found.',
      titleStyle: TextFormats.subheadline.copyWith(color: AppColors.faint),
      // Not after a search that failed: there may well be trips that day.
      subtitle: _own == null || widget.plans != null
          ? null
          : '${nothingOnDayText(widget.params.time, tz: widget.params.timeTz)}.',
    ),
  );

  /// What parts the route at [index] of [routes] from the one before it: that
  /// it is the first too late, and the day it leaves, where it is the first
  /// listed on it. Null for neither. In a search by arrival, the late ones
  /// start at [center].
  ///
  /// The list opens with a day too: a search for today or now is not named
  /// anywhere else on the screen. It is the day a route leaves, for a search
  /// by arrival as well: that is the day the rider has to be there. Under the
  /// marker, as it is about the routes below alone.
  Widget? _dividers(List<Itinerary> routes, int index, {required int center}) {
    PlaceTime leaving(Itinerary route) =>
        (at: route.startTime, tz: route.startTz);
    final leaves = leaving(routes[index]);
    final before = index == 0 ? null : leaving(routes[index - 1]);
    final dividers = [
      if (_arriveBy case final by? when index == center)
        TooLateDivider(by: by, tz: widget.params.timeTz),
      if (startsDay(leaves, before: before))
        DateLabel.divider(leaves.at, tz: leaves.tz),
    ];
    if (dividers.isEmpty) return null;
    return Padding(
      // Level with the text on the cards under it.
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
      child: Column(spacing: 10, children: dividers),
    );
  }

  /// Tiles for [results], the marks among them worked out once.
  Widget Function(Itinerary) _tileBuilder(List<Itinerary> results) {
    final marks = ResultMarks.of(results, now: _now);
    return (itinerary) => _buildItineraryTile(itinerary, marks);
  }

  Widget _buildItineraryTile(Itinerary itinerary, ResultMarks marks) {
    final card = GestureDetector(
      onTap: () => _openItinerary(itinerary),
      child: ItineraryCard(
        itinerary: itinerary,
        fromName: widget.params.fromName,
        toName: widget.params.toName,
        marks: marks.of(itinerary),
      ),
    );
    // Only the routes Show added: in a list of nothing else, the warning at
    // the top already says what they all ask.
    if (!_showFaster || !_faster.contains(itinerary)) return card;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OverrunTags(overruns: overrunsOf(itinerary, _limits)),
        card,
      ],
    );
  }

  Widget _buildLoadingSkeleton() {
    return const SkeletonList(
      itemCount: 5,
      itemHeight: 80,
      itemMargin: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    );
  }
}

class ItineraryCard extends StatefulWidget {
  final Itinerary itinerary;

  /// Passed through to the save action so a kept trip is named after the
  /// places the user searched for.
  final String? fromName;
  final String? toName;

  /// What makes it stand out among the other results.
  final Set<ResultMark> marks;

  const ItineraryCard({
    super.key,
    required this.itinerary,
    this.fromName,
    this.toName,
    this.marks = const {},
  });

  @override
  State<ItineraryCard> createState() => _ItineraryCardState();
}

class _ItineraryCardState extends State<ItineraryCard>
    with SingleTickerProviderStateMixin {
  /// The id it would be saved under, to tell which plan it is.
  late String? _savedId = SavedTrip.idOf(widget.itinerary);

  late final Timer _departInTimer;
  late final AnimationController _realTimeIconController;

  @override
  void initState() {
    super.initState();
    _departInTimer = Timer.periodic(_kDepartsInTick, (_) {
      if (mounted) setState(() {});
    });
    _realTimeIconController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
  }

  @override
  void didUpdateWidget(ItineraryCard old) {
    super.didUpdateWidget(old);
    if (identical(old.itinerary, widget.itinerary)) return;
    _savedId = SavedTrip.idOf(widget.itinerary);
  }

  /// The letter it has as a plan of a saved trip. Null for a trip saved on
  /// its own, which its bookmark says.
  String? _planLetterIn(List<SavedTrip> saved) =>
      SavedJourney.find(saved, _savedId, widget.itinerary)?.plan.letter;

  @override
  void dispose() {
    _departInTimer.cancel();
    _realTimeIconController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final itinerary = widget.itinerary;
    final showCalories = context.select<ThemeProvider, bool>(
      (theme) => theme.showCalories,
    );
    final departure = departureLabel(itinerary, now: DateTime.now());
    final firstNonWalkingLeg = itinerary.legs
        .where((leg) => leg.mode != 'WALK')
        .firstOrNull;
    final hasFirstLegRealTime = firstNonWalkingLeg?.realTime ?? false;
    final facts = _facts(showCalories: showCalories);
    // On a line of their own once the first one is full.
    final isLarge = isTextLarge(context);
    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _duration(),
                    if (departure != null)
                      Text(
                        departure.text,
                        style: TextFormats.footnote.copyWith(
                          color: departure.hasDeparted
                              ? AppColors.disrupted
                              : AppColors.black.withValues(alpha: 0.7),
                        ),
                      ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!isLarge)
                    for (final fact in facts) ...[
                      const SizedBox(width: 12),
                      fact,
                    ],
                  if (itinerary.isDirect || hasFirstLegRealTime)
                    const SizedBox(width: 12),
                  if (itinerary.isDirect) ...[
                    Text(
                      'Direct',
                      style: TextFormats.body.copyWith(
                        color: AppColors.accentOf(context),
                      ),
                    ),
                    if (hasFirstLegRealTime) const SizedBox(width: 8),
                  ],
                  if (hasFirstLegRealTime)
                    FadeTransition(
                      opacity: Tween<double>(
                        begin: 1.0,
                        end: 0.4,
                      ).animate(_realTimeIconController),
                      child: Icon(
                        UiIcons.live,
                        size: 14,
                        color: AppColors.accentOf(context),
                      ),
                    ),
                  SaveTripButton(
                    itinerary: itinerary,
                    fromName: widget.fromName,
                    toName: widget.toName,
                    size: 18,
                    padding: const EdgeInsets.only(left: 10),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          ValueListenableBuilder<List<SavedTrip>>(
            valueListenable: SavedTripsService.savedTripsListenable,
            builder: (context, saved, _) => TimedJourneyBars(
              itinerary: itinerary,
              isFirstToArrive: widget.marks.contains(ResultMark.earliest),
              planLetter: _planLetterIn(saved),
            ),
          ),
          if (isLarge) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: facts,
            ),
          ],
        ],
      ),
    );
  }

  Widget _duration() {
    final isShortest = widget.marks.contains(ResultMark.shortest);
    return Text(
      formatDuration(widget.itinerary.duration),
      style: TextFormats.calloutMedium.copyWith(
        color: isShortest ? AppColors.accentOf(context) : AppColors.black,
      ),
    );
  }

  /// What else tells results apart: what this one is best at, then an icon
  /// and a count each.
  List<Widget> _facts({required bool showCalories}) {
    final itinerary = widget.itinerary;
    final offSchedule = _legsOffSchedule();
    // The same count the itinerary's header gives.
    final notices = journeyNotices(itinerary.legs).length;
    String counted(int count, String one, String many) =>
        '$count ${count == 1 ? one : many}';
    final marks = widget.marks;
    final icons = [
      for (final mark in [ResultMark.shortest, ResultMark.earliest])
        if (marks.contains(mark)) ResultMarkIcon(mark),
    ];
    return [
      // One fact of two icons, closer than two facts: with a gap for each,
      // the countdown beside them would not fit its line.
      if (icons.isNotEmpty)
        Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: icons),
      _Fact(
        icon: UiIcons.changes,
        count: itinerary.transfers,
        label: changesLabel(itinerary.transfers, marks),
        isMarked: marks.contains(ResultMark.fewestChanges),
      ),
      if (showCalories && itinerary.walkingDistance > 0)
        _Fact(
          icon: UiIcons.calories,
          count: itinerary.calories,
          label: counted(itinerary.calories, 'calorie', 'calories'),
        ),
      if (offSchedule > 0)
        _Fact(
          icon: UiIcons.offSchedule,
          count: offSchedule,
          label: '$offSchedule off schedule',
        ),
      if (notices > 0)
        _Fact(
          icon: UiIcons.warning,
          count: notices,
          label: counted(notices, 'notice', 'notices'),
        ),
      if (itinerary.hasTicketInfo)
        const _Fact(icon: UiIcons.fare, label: 'Ticket information'),
    ];
  }

  /// How many legs leave or get in at another time than planned.
  int _legsOffSchedule() {
    bool isOff(DateTime? planned, DateTime actual) =>
        (computeDelay(planned, actual)?.inMinutes ?? 0) != 0;
    return widget.itinerary.legs
        .where(
          (leg) =>
              isOff(leg.scheduledStartTime, leg.startTime) ||
              isOff(leg.scheduledEndTime, leg.endTime),
        )
        .length;
  }
}

/// An icon and how many of what it stands for, on a result's card.
class _Fact extends StatelessWidget {
  const _Fact({
    required this.icon,
    required this.label,
    this.count,
    this.isMarked = false,
  });

  final IconData icon;
  final int? count;

  /// Read out in the icon's place.
  final String label;

  /// Whether it is the best among the results, and so in the accent.
  final bool isMarked;

  @override
  Widget build(BuildContext context) {
    final color = isMarked ? AppColors.accentOf(context) : null;
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color ?? AppColors.muted),
          if (count != null) ...[
            const SizedBox(width: 4),
            Text('$count', style: AppText.footnote.copyWith(color: color)),
          ],
        ],
      ),
    );
  }
}

/// Above the list while something is locked: what is, and the way back to
/// all the results of the search.
class _LockedJourneyHint extends StatelessWidget {
  const _LockedJourneyHint({required this.controller});

  final JourneyLocksController controller;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    // In the Mesh's words: a search on from a change is for a backup.
    final parts = [
      if (controller.catching case final target?)
        [
          'Ways to catch ${target.upTo.displayName ?? 'this ride'}',
          if (controller.catchingFrom case final from?) fromPlace(from),
        ].join(' '),
      if (controller.lock case final lock?) 'Backups from ${lock.upTo.to.name}',
      for (final station in controller.stations) 'via ${station.name}',
    ];
    final status = controller.searching ? 'Searching…' : controller.problem;
    return CustomCard.filled(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      padding: const EdgeInsets.all(12),
      backgroundColor: AppColors.accentWash(accent),
      borderRadius: BorderRadius.circular(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${_capitalised(parts.join(', '))}.',
            style: TextFormats.footnote.copyWith(
              color: AppColors.black.withValues(alpha: 0.8),
            ),
          ),
          if (status != null) ...[
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  status,
                  style: TextFormats.caption.copyWith(
                    color: controller.searching
                        ? AppColors.black.withValues(alpha: 0.6)
                        : AppColors.disrupted,
                  ),
                ),
                if (controller.canRetry) RetryLink(onTap: controller.retry),
              ],
            ),
          ],
          const SizedBox(height: 8),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: controller.clear,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(UiIcons.reset, size: 14, color: accent),
                  const SizedBox(width: 6),
                  Text(
                    'Show all results again',
                    style: TextFormats.footnote.copyWith(color: accent),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// What a search taking a trip further is, in a line: from (or to) the
/// trip's end, when, and with which options; tapped, the search card.
class _SearchLine extends StatelessWidget {
  const _SearchLine({
    required this.params,
    required this.fixed,
    required this.onTap,
  });

  final RoutingParams params;
  final RouteFieldKind fixed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final (time, tz) = (params.time.dateTime, params.timeTz);
    final end = fixed == RouteFieldKind.from
        ? 'From ${params.fromName ?? 'your trip'}'
        : 'To ${params.toName ?? 'your trip'}';
    final when =
        '${params.time.isArriveBy ? 'by' : 'after'} '
        '${formatDate(time, tz: tz)} ${formatTime(time, tz: tz)}';
    final options =
        params.options == null ||
            params.options == RoutingOptionsService.optionsListenable.value
        ? 'your default options'
        : 'options changed';
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Semantics(
        button: true,
        label: '$end, $when, $options. Change the search',
        excludeSemantics: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '$end · $when · $options',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextFormats.footnote.copyWith(color: AppColors.muted),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Change',
                style: TextFormats.footnote.copyWith(color: accent),
              ),
              Icon(UiIcons.next, size: 14, color: accent),
            ],
          ),
        ),
      ),
    );
  }
}

/// List and Mesh as tabs across the screen, the selected one underlined in
/// the accent.
class ResultsViewTabs extends StatelessWidget {
  const ResultsViewTabs({
    super.key,
    required this.selected,
    required this.first,
    required this.onSelect,
  });

  final ResultsView selected;

  /// The tab on the left: the rider's default view.
  final ResultsView first;
  final ValueChanged<ResultsView> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.hairline)),
      ),
      child: Row(
        children: [
          for (final view in [
            first,
            ...ResultsView.values.where((v) => v != first),
          ])
            switch (view) {
              ResultsView.list => _tab(context, view, 'List', UiIcons.list),
              ResultsView.graph => _tab(context, view, 'Mesh', UiIcons.mesh),
            },
        ],
      ),
    );
  }

  Widget _tab(
    BuildContext context,
    ResultsView view,
    String label,
    IconData icon,
  ) {
    final accent = AppColors.accentOf(context);
    final isSelected = view == selected;
    final ink = isSelected ? accent : AppColors.black.withValues(alpha: 0.5);
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onSelect(view),
        child: Semantics(
          button: true,
          selected: isSelected,
          child: Container(
            height: 40,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: isSelected ? accent : const Color(0x00000000),
                  width: 2.5,
                ),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 16, color: ink),
                const SizedBox(width: 6),
                Text(label, style: TextFormats.body.copyWith(color: ink)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// [text] with its first letter upper case.
String _capitalised(String text) =>
    text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';
