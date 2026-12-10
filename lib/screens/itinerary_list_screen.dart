import 'dart:async';

import 'package:transportia/services/transitous_geocode_service.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/utils/leg_helper.dart';
import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../models/trip_group.dart';
import '../models/time_selection.dart';
import '../widgets/custom_card.dart';
import '../widgets/empty_state.dart';
import '../models/itinerary.dart';
import '../models/itinerary_response.dart';
import '../models/my_location.dart';
import '../models/routing_options.dart';
import '../providers/journey_locks_controller.dart';
import '../providers/save_target.dart';
import '../services/saved_trips_service.dart';
import '../providers/theme_provider.dart';
import '../services/location_service.dart';
import '../services/plan_request.dart';
import '../services/journey_graph_service.dart';
import '../services/recent_trips_service.dart';
import '../services/routing_options_service.dart';
import '../services/routing_service.dart';
import '../theme/app_colors.dart';
import '../widgets/custom_app_bar.dart';
import '../utils/still_works.dart';
import '../utils/departure_label.dart';
import '../utils/leg_notices.dart';
import '../utils/color_utils.dart';
import '../utils/duration_formatter.dart';
import '../utils/journey_graph.dart';
import '../utils/app_log.dart';
import '../utils/log_caught.dart';
import '../utils/street_leg_limits.dart';
import '../utils/time_utils.dart';
import 'connection_info_screen.dart';
import 'itinerary_detail_screen.dart';
import '../widgets/bidirectional_paged_list.dart';
import '../widgets/journey/journey_graph_panel.dart';
import '../widgets/route_badge_pill.dart';
import '../widgets/save_trip_button.dart';
import '../widgets/skeletons/skeleton_list.dart';
import '../widgets/street_leg_notices.dart';
import '../theme/app_text.dart';

const String _kLog = 'ItineraryListScreen';

/// How often each result's "departs in" countdown is redrawn. A minute is
/// the resolution the countdown itself is printed at.
const Duration _kDepartsInTick = Duration(minutes: 1);

/// The two ways the results can be shown.
enum ResultsView { list, graph }

class ItineraryListScreen extends StatefulWidget {
  final FutureOr<double> fromLat;
  final FutureOr<double> fromLon;
  final double toLat;
  final double toLon;
  final TimeSelection timeSelection;
  final TransitousLocationSuggestion? fromSelection;
  final TransitousLocationSuggestion? toSelection;

  /// The options this search was configured with.
  ///
  /// Null for journeys nobody configured — a deep link, or a second opinion
  /// on a saved trip — which fall back to the stored defaults. Either way the
  /// value is resolved once and reused for every page, so a later edit to the
  /// defaults cannot make the next page a different search from the first.
  final RoutingOptions? options;

  final ResultsView initialView;

  /// A journey fixed up to a ride, for the graph to search on from: set
  /// when a change on an itinerary is to be replaced.
  final RideLock? lockedUpTo;

  /// Where saves from these results go; see [SaveTarget]. Null for a fresh
  /// search, which gets one of its own.
  final SaveTarget? saveTarget;

  const ItineraryListScreen({
    super.key,
    required this.fromLat,
    required this.fromLon,
    required this.toLat,
    required this.toLon,
    required this.timeSelection,
    this.options,
    this.fromSelection,
    this.toSelection,
    this.initialView = ResultsView.list,
    this.lockedUpTo,
    this.saveTarget,
  }) : plans = null,
       plansGroup = null;

  /// The plans of the saved trip [group] side by side in the Mesh, as they
  /// are saved, rather than a search: how a trip whose every plan was just
  /// joined on to a further destination or an earlier start is shown.
  ItineraryListScreen.plansOf(TripGroup group, {super.key})
    : fromLat = group.main.fromLat,
      fromLon = group.main.fromLon,
      toLat = group.main.toLat,
      toLon = group.main.toLon,
      timeSelection = group.main.timeSelection,
      options = null,
      fromSelection = TransitousLocationSuggestion(
        id: 'saved-from-${group.main.id}',
        name: group.main.fromName,
        lat: group.main.fromLat,
        lon: group.main.fromLon,
        type: 'PLACE',
      ),
      toSelection = TransitousLocationSuggestion(
        id: 'saved-to-${group.main.id}',
        name: group.main.toName,
        lat: group.main.toLat,
        lon: group.main.toLon,
        type: 'PLACE',
      ),
      initialView = ResultsView.graph,
      lockedUpTo = null,
      saveTarget = null,
      plans = [for (final plan in group.plans) plan.itinerary],
      plansGroup = group.id;

  /// Shown instead of a search's results: a saved trip's plans. Null for a
  /// search.
  final List<Itinerary>? plans;

  /// The trip [plans] are of, which saves from here go to.
  final String? plansGroup;

  /// The way out when a plan of [group] breaks, as a link's words and
  /// action: before the trip is near, the trip searched again at its time;
  /// once near or under way, from where the rider is. Saves from either go
  /// into the trip.
  static ({String label, VoidCallback onTap}) recoveryFor(
    BuildContext context,
    TripGroup group,
    DateTime now,
  ) {
    final main = group.main;
    final to = TransitousLocationSuggestion(
      id: 'saved-to-${main.id}',
      name: main.toName,
      lat: main.toLat,
      lon: main.toLon,
      type: 'PLACE',
    );
    void open(TransitousLocationSuggestion from, TimeSelection time) =>
        unawaited(
          openOverRoutingScreen(
            Navigator.of(context),
            from: from,
            to: to,
            time: time,
            saveTarget: SaveTarget(group.id),
          ),
        );
    if (recoversFromHere(main.departureTime, now)) {
      return (
        label: 'Other ways from where you are',
        onTap: () => open(
          myLocationSuggestion,
          TimeSelection(dateTime: now, isArriveBy: false),
        ),
      );
    }
    return (
      label: 'Search this trip again',
      onTap: () => open(
        TransitousLocationSuggestion(
          id: 'saved-from-${main.id}',
          name: main.fromName,
          lat: main.fromLat,
          lon: main.fromLon,
          type: 'PLACE',
        ),
        main.timeSelection,
      ),
    );
  }

  /// Shows results for a journey the routing screen did not search for, with
  /// the routing screen underneath holding the same journey — so Back lands
  /// where the search can be changed, not on whatever was open before.
  ///
  /// A [from] of My Location is resolved to the rider's position here.
  static Future<void> openOverRoutingScreen(
    NavigatorState navigator, {
    required TransitousLocationSuggestion from,
    required TransitousLocationSuggestion to,
    required TimeSelection time,
    SaveTarget? saveTarget,
  }) async {
    // Resolved once and handed to both, so the fields and the results
    // describe the same search.
    final options = await RoutingOptionsService.load();
    if (!navigator.mounted) return;

    // Asked before the tabs are uncovered: the shell brings the routing tab
    // forward for it and the routing screen takes it from there.
    PlanRequests.ask(
      PlanRequest(from: from, to: to, time: time, options: options),
    );
    navigator.popUntil((route) => route.isFirst);

    final FutureOr<double> fromLat;
    final FutureOr<double> fromLon;
    if (from.isMyLocation) {
      final position = LocationService.currentPosition();
      fromLat = position.then((p) => p.latitude);
      fromLon = position.then((p) => p.longitude);
    } else {
      fromLat = from.lat;
      fromLon = from.lon;
    }
    unawaited(
      navigator.openScreen(
        ItineraryListScreen(
          fromLat: fromLat,
          fromLon: fromLon,
          toLat: to.lat,
          toLon: to.lon,
          timeSelection: time,
          options: options,
          fromSelection: from.isMyLocation ? null : from,
          toSelection: to,
          saveTarget: saveTarget,
        ),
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
  int _shownCenter = 0;

  /// The routes from [_wider] that beat the rider's own, see
  /// [fasterBeyondLimits]. Empty when [_widerInstead].
  List<Itinerary> _faster = const [];

  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _isLoadingPrevious = false;
  double? _fromLat;
  double? _fromLon;
  RoutingOptions? _options;
  late final ScrollController _scrollController;
  bool _appliedInitialPreviousOffset = false;
  late ResultsView _view = widget.initialView;

  /// Where saves from these results go, shared with the detail screens they
  /// open.
  late final SaveTarget _saveTarget =
      widget.saveTarget ?? SaveTarget(widget.plansGroup);

  /// What is locked, shared by the list and the graph.
  late final JourneyLocksController _locks = JourneyLocksController(
    query: _query,
    initialLock: widget.lockedUpTo,
  )..addListener(_locksChanged);
  static const Key _centerKey = ValueKey('itineraries-center');

  /// Breathing room under the last result.
  static const double _kListBottomSpacing = 16.0;

  /// The search that is listed, and so the one the list pages.
  _Pages? get _listed => _widerInstead ? _wider : _own;

  StreetLegLimits get _limits =>
      StreetLegLimits.of(_options ?? RoutingOptions.defaults);

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    SavedTripsService.savedTripsListenable.addListener(_adoptSaveTarget);
    _loadInitial();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _locks.dispose();
    SavedTripsService.savedTripsListenable.removeListener(_adoptSaveTarget);
    if (widget.saveTarget == null) _saveTarget.dispose();
    super.dispose();
  }

  /// Results that show a plan of exactly one saved trip save into it.
  void _adoptSaveTarget() => _saveTarget.adoptFromResults(
    _shown,
    SavedTripsService.savedTripsListenable.value,
  );

  void _locksChanged() => setState(() {});

  /// This search, for the locks to search again: from where it starts once
  /// that is known, and until then from where a journey fixed in advance
  /// starts.
  JourneyQuery _query() {
    final origin = widget.lockedUpTo?.itinerary.legs.first.from;
    return JourneyQuery(
      fromLat: _fromLat ?? origin!.lat,
      fromLon: _fromLon ?? origin!.lon,
      toLat: widget.toLat,
      toLon: widget.toLon,
      time: widget.timeSelection,
      options: _options ?? widget.options,
    );
  }

  Future<ItineraryResponse> _search({String? cursor, bool wider = false}) =>
      RoutingService.findRoutesPaginated(
        fromLat: _fromLat!,
        fromLon: _fromLon!,
        toLat: widget.toLat,
        toLon: widget.toLon,
        timeSelection: widget.timeSelection,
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
      _fromLat = await Future<double>.value(widget.fromLat);
      _fromLon = await Future<double>.value(widget.fromLon);
      final options = widget.options ?? await RoutingOptionsService.load();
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
    if (_appliedInitialPreviousOffset) return;
    if (_listed?.previous == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      scrollPastSeePrevious(_scrollController);
      _appliedInitialPreviousOffset = true;
    });
  }

  void _showFasterRoutes() => setState(() {
    _showFaster = true;
    _refreshShown();
  });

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
    context.watch<ThemeProvider>();
    // After the frame: adopting tells the save buttons, which mustn't be
    // rebuilt in the middle of this build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _adoptSaveTarget();
    });
    return Container(
      color: AppColors.white,
      child: SafeArea(
        child: Column(
          children: [
            CustomAppBar(
              title: widget.plans == null ? 'Search Results' : 'Trip Mesh View',
            ),
            ResultsViewTabs(
              selected: _view,
              onSelect: (view) {
                if (view == _view) return;
                AppLog.info(_kLog, 'Showing the ${view.name}');
                setState(() => _view = view);
              },
            ),
            if (_view == ResultsView.list && _locks.isLocked)
              _LockedJourneyHint(
                controller: _locks,
                originName: widget.fromSelection?.name,
              ),
            if (_view == ResultsView.list)
              if (_streetLegNotice() case final notice?)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                  child: notice,
                ),
            Expanded(
              child: _view == ResultsView.graph
                  ? _buildGraph()
                  : _locks.results != null
                  ? _buildLockedList(_locks.results!)
                  : _isLoading
                  ? _buildLoadingSkeleton()
                  : _shown.isEmpty
                  ? _buildEmpty()
                  : BidirectionalPagedList<Itinerary>(
                      controller: _scrollController,
                      centerKey: _centerKey,
                      items: _shown,
                      centerIndex: _shownCenter,
                      itemBuilder: _buildItineraryTile,
                      hasPrevious: _listed?.previous != null,
                      hasNext: _listed?.next != null,
                      isLoadingPrevious: _isLoadingPrevious,
                      isLoadingNext: _isLoadingMore,
                      onLoadPrevious: _loadPrevious,
                      onLoadNext: _loadMore,
                      trailingExtent: _kListBottomSpacing,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  void _openItinerary(Itinerary itinerary) {
    // Named as the save button names it, so the recent entry and a saved
    // copy of the same connection share an id.
    unawaited(
      RecentTripsService.record(
        itinerary,
        fromName: widget.fromSelection?.name,
        toName: widget.toSelection?.name,
      ),
    );
    context.openScreen(
      ItineraryDetailScreen(
        itinerary: itinerary,
        fromName: widget.fromSelection?.name,
        toName: widget.toSelection?.name,
        saveTarget: _saveTarget,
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
      saveTarget: _saveTarget,
      savedPlans: widget.plans != null,
      fromName: widget.fromSelection?.name,
      toName: widget.toSelection?.name,
      onRideDetails: (leg) {
        final tripId = leg.tripId;
        if (tripId == null) return;
        context.openScreen(ConnectionInfoScreen(tripId: tripId));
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

  /// What the locks found: one search's results, with no pages around them.
  Widget _buildLockedList(List<Itinerary> locked) {
    return BidirectionalPagedList<Itinerary>(
      controller: _scrollController,
      centerKey: _centerKey,
      items: locked,
      centerIndex: 0,
      itemBuilder: _buildItineraryTile,
      hasPrevious: false,
      hasNext: false,
      isLoadingPrevious: false,
      isLoadingNext: false,
      onLoadPrevious: () async {},
      onLoadNext: () async {},
      trailingExtent: _kListBottomSpacing,
    );
  }

  Widget _buildEmpty() => Center(
    child: EmptyState(
      title: 'No routes found.',
      titleStyle: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: AppColors.black.withValues(alpha: 0.5),
      ),
    ),
  );

  Widget _buildItineraryTile(Itinerary itinerary) {
    final card = GestureDetector(
      onTap: () => _openItinerary(itinerary),
      child: ItineraryCard(
        itinerary: itinerary,
        fromName: widget.fromSelection?.name,
        toName: widget.toSelection?.name,
        saveTarget: _saveTarget,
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
      itemHeight: 100,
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

  /// Where its save goes; see [SaveTarget].
  final SaveTarget? saveTarget;

  const ItineraryCard({
    super.key,
    required this.itinerary,
    this.fromName,
    this.toName,
    this.saveTarget,
  });

  @override
  State<ItineraryCard> createState() => _ItineraryCardState();
}

class _ItineraryCardState extends State<ItineraryCard>
    with SingleTickerProviderStateMixin {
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
    final delaySummary = _delaySummaryLabel();
    final departure = departureLabel(itinerary, now: DateTime.now());
    final firstNonWalkingLeg = itinerary.legs
        .where((leg) => leg.mode != 'WALK')
        .firstOrNull;
    final hasFirstLegRealTime = firstNonWalkingLeg?.realTime ?? false;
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
                    Text(
                      formatDuration(itinerary.duration),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: AppColors.black,
                      ),
                    ),
                    if (departure != null)
                      Text(
                        departure.text,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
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
                  if (itinerary.isDirect) ...[
                    Text(
                      'Direct',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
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
                        LucideIcons.radio,
                        size: 14,
                        color: AppColors.accentOf(context),
                      ),
                    ),
                  SaveTripButton(
                    itinerary: itinerary,
                    fromName: widget.fromName,
                    toName: widget.toName,
                    saveTarget: widget.saveTarget,
                    size: 18,
                    padding: const EdgeInsets.only(left: 10),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${formatTime(itinerary.startTime)} - ${formatTime(itinerary.endTime)}',
            style: AppText.bodyMuted,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8.0,
            runSpacing: 4.0,
            children: itinerary.legs.map((leg) => LegWidget(leg: leg)).toList(),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 12.0,
              vertical: 10.0,
            ),
            child: SizedBox(
              height: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.black.withValues(alpha: 0.2),
                ),
              ),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(
                    LucideIcons.repeat,
                    size: 16,
                    color: AppColors.black.withValues(alpha: 0.6),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${itinerary.transfers}',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.black.withValues(alpha: 0.8),
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (showCalories && itinerary.walkingDistance > 0) ...[
                    Icon(
                      LucideIcons.flame,
                      size: 16,
                      color: AppColors.black.withValues(alpha: 0.6),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${itinerary.calories}',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.black.withValues(alpha: 0.8),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  if (delaySummary != null) ...[
                    Icon(
                      LucideIcons.clock,
                      size: 16,
                      color: AppColors.black.withValues(alpha: 0.5),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      delaySummary,
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.black.withValues(alpha: 0.8),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  // The same count the itinerary's header gives.
                  if (journeyNotices(itinerary.legs).length case final count
                      when count > 0) ...[
                    Icon(
                      LucideIcons.triangleAlert,
                      size: 16,
                      color: AppColors.black.withValues(alpha: 0.6),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '$count',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.black.withValues(alpha: 0.8),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  if (itinerary.hasTicketInfo)
                    Icon(
                      LucideIcons.ticket,
                      size: 16,
                      color: AppColors.black.withValues(alpha: 0.6),
                    ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'More',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.accentOf(context),
                    ),
                  ),
                  SizedBox(width: 4),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 16,
                    color: AppColors.accentOf(context),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  String? _delaySummaryLabel() {
    int affected = 0;
    bool hasPositive(Duration? d) => d != null && d.inMinutes > 0;
    bool hasNegative(Duration? d) => d != null && d.inMinutes < 0;

    for (final leg in widget.itinerary.legs) {
      final depDelay = computeDelay(leg.scheduledStartTime, leg.startTime);
      final arrDelay = computeDelay(leg.scheduledEndTime, leg.endTime);
      if (hasPositive(depDelay) ||
          hasPositive(arrDelay) ||
          hasNegative(depDelay) ||
          hasNegative(arrDelay)) {
        affected++;
      }
    }

    if (affected == 0) return null;
    return '$affected';
  }
}

class LegWidget extends StatelessWidget {
  final Leg leg;

  const LegWidget({super.key, required this.leg});

  @override
  Widget build(BuildContext context) {
    IconData icon = getLegIcon(leg.mode);
    final routeColor = lineColor(leg.routeColor);
    final badgeColor =
        routeColor ??
        (leg.mode == 'WALK'
            ? const Color(0x00000000)
            : AppColors.accentOf(context));
    final labelColor = routeColor != null
        ? onLineColor(routeColor, leg.routeTextColor)
        : (leg.mode != 'WALK' ? AppColors.solidWhite : AppColors.black);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 18,
          child: Center(
            child: Icon(
              icon,
              size: 16,
              color: AppColors.black.withValues(alpha: 0.5),
            ),
          ),
        ),
        const SizedBox(width: 4),
        if (leg.displayName != null)
          RouteBadgePill(
            label: leg.displayName!.isNotEmpty
                ? leg.displayName!
                : getTransitModeName(leg.mode),
            background: badgeColor,
            foreground: labelColor,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            fontSize: 14,
          ),
      ],
    );
  }
}

/// Above the list while something is locked: what is, and the way back to
/// searching the whole journey again.
class _LockedJourneyHint extends StatelessWidget {
  const _LockedJourneyHint({required this.controller, this.originName});

  final JourneyLocksController controller;

  /// Where the search started, when it was a named place rather than the
  /// rider's position.
  final String? originName;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    // In the Mesh's words: a search on from a change is for a backup.
    final parts = [
      if (controller.catching case final target?)
        'Ways to catch ${target.upTo.displayName ?? 'this ride'}',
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
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.black.withValues(alpha: 0.8),
            ),
          ),
          if (status != null) ...[
            const SizedBox(height: 4),
            Text(
              status,
              style: TextStyle(
                fontSize: 12,
                color: controller.searching
                    ? AppColors.black.withValues(alpha: 0.6)
                    : AppColors.disrupted,
              ),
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
                  Icon(LucideIcons.rotateCcw, size: 14, color: accent),
                  const SizedBox(width: 6),
                  Text(
                    originName == null
                        ? 'Search from the start'
                        : 'Search from $originName',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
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

/// List and Graph as tabs across the screen, the selected one underlined in
/// the accent.
class ResultsViewTabs extends StatelessWidget {
  const ResultsViewTabs({
    super.key,
    required this.selected,
    required this.onSelect,
  });

  final ResultsView selected;
  final ValueChanged<ResultsView> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.hairline)),
      ),
      child: Row(
        children: [
          _tab(context, ResultsView.list, 'List', LucideIcons.list),
          _tab(context, ResultsView.graph, 'Mesh', LucideIcons.route),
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
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: ink,
                  ),
                ),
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
