import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:provider/provider.dart';
import '../theme/ui_icons.dart';
import '../providers/theme_provider.dart';
import '../theme/app_colors.dart';
import '../models/time_selection.dart';
import '../models/stop_time.dart';
import '../screens/connection_info_screen.dart';
import '../services/location_service.dart';
import '../services/favorites_service.dart';
import '../services/place_zone_service.dart';
import '../services/saved_places_service.dart';
import '../services/stop_times_service.dart';
import '../screens/location_search_screen.dart';
import '../services/transitous_geocode_service.dart';
import '../utils/color_utils.dart';
import '../navigation/back_step.dart';
import '../navigation/routes.dart';
import '../utils/app_log.dart';
import '../utils/leg_helper.dart' show getLegIcon;
import '../utils/log_caught.dart';
import '../utils/nearby_stops.dart';
import '../utils/other_day.dart';
import '../utils/reported_time.dart';
import '../utils/stop_time_utils.dart';
import '../widgets/app_screen.dart';
import '../widgets/buttons/pill_button.dart';
import '../widgets/date_label.dart';
import '../widgets/delayed_time.dart';
import '../widgets/error_notice.dart';
import '../widgets/gtfs_fields_row.dart';
import '../widgets/nearby_departures_section.dart';
import '../widgets/other_day_notice.dart';
import '../widgets/route_badge_pill.dart';
import '../widgets/skeletons/skeleton_list.dart';
import '../widgets/bidirectional_paged_list.dart';
import '../widgets/time_selection_overlay.dart';
import '../widgets/validation_toast.dart';
import '../theme/app_text.dart';
import '../theme/text_formats.dart';

const String _kLog = 'TimetablesScreen';

class TimetablesScreen extends StatefulWidget {
  const TimetablesScreen({
    super.key,
    this.initialStop,
    this.isOpen = true,
    this.buildNearby = _buildNearby,
    this.clock = DateTime.now,
  });

  /// Whether this tab is the one showing. The tabs are all kept built, so
  /// without it the Near you list would ask where the rider is at launch
  /// rather than when they open Timetables.
  final bool isOpen;

  final TransitousLocationSuggestion? initialStop;

  /// Builds the Near you list around a position; swapped in drafts and
  /// tests, which have no position and no network.
  final NearbyBuilder buildNearby;

  /// Injected so tests can say what time it is.
  final DateTime Function() clock;

  static NearbySectionBuilder _buildNearby(LatLng? center) =>
      (buildRow, buildMessage) => NearbyDeparturesSection(
        center: center,
        buildRow: buildRow,
        buildMessage: buildMessage,
      );

  @override
  State<TimetablesScreen> createState() => _TimetablesScreenState();
}

typedef NearbyBuilder = NearbySectionBuilder Function(LatLng? center);

class _TimetablesScreenState extends State<TimetablesScreen> {
  /// What the board is for: Now for every stop newly picked, until the rider
  /// picks a time.
  late TimeSelection _timeSelection = _nowSelection();

  /// The time [_stopTimes] were asked for. For Now, the moment of asking:
  /// [_timeSelection]'s own may be long past.
  TimeSelection? _searchedTime;

  /// Counts what the board is asked for, so an answer for a stop or time it
  /// has moved on from is dropped, whichever order they arrive in.
  int _boardId = 0;

  /// The stop search is open over the board, to pick another stop.
  bool _isChangingStop = false;

  LatLng? _lastUserLatLng;
  TransitousLocationSuggestion? _selectedStop;
  List<StopTime>? _stopTimes;
  int _centerIndex = 0;
  bool _isLoadingStopTimes = false;

  /// Why the last load failed, or null. Held rather than toasted so the body
  /// has something to show instead of falling back to the stop picker.
  String? _stopTimesError;

  String? _nextPageCursor;
  bool _isLoadingMore = false;
  String? _previousPageCursor;
  bool _isLoadingPrevious = false;
  late final ScrollController _resultsScrollController;
  bool _appliedInitialPreviousOffset = false;
  static const Key _centerKey = ValueKey('stop-times-center');

  /// Gutter the result cards sit inside.
  static const double _kResultsHorizontalPadding = 20.0;

  /// Clearance under the last result for the floating nav bar.
  static const double _kResultsBottomSpacing = 96.0;

  bool get _hasPreviousPage => _previousPageCursor?.isNotEmpty ?? false;
  bool get _hasNextPage => _nextPageCursor?.isNotEmpty ?? false;
  DateTime? get _startTimeParam =>
      _timeSelection.isNow ? null : _timeSelection.dateTime;

  /// The time zone of the stop, which the time asked for counts in: its own, or
  /// what its departures say.
  String? _tz;

  /// Puts the board in the time zone [tz], where none was known. The digits
  /// picked stay; whether that moved the time asked for.
  bool _learnZone(String? tz) {
    if (_tz != null || tz == null) return false;
    final asked = _timeSelection;
    setState(() {
      _tz = tz;
      _timeSelection = asked.movedTo(from: null, to: tz);
    });
    return !_timeSelection.dateTime.isAtSameMomentAs(asked.dateTime);
  }

  TimeSelection _nowSelection() => TimeSelection(
    dateTime: widget.clock(),
    isArriveBy: false,
    isDefaultNow: true,
  );

  String? _normalizeCursor(String? cursor) {
    if (cursor == null || cursor.isEmpty) return null;
    return cursor;
  }

  @override
  void initState() {
    super.initState();
    _resultsScrollController = ScrollController();
    _checkLocationPermission();
    unawaited(FavoritesService.getFavorites());
    _applyInitialStop(widget.initialStop);
  }

  @override
  void didUpdateWidget(covariant TimetablesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Each request is a new suggestion, so the same stop asked for again,
    // after back cleared it, still opens.
    if (!identical(widget.initialStop, oldWidget.initialStop)) {
      _applyInitialStop(widget.initialStop);
    }
    // Where the rider is now, for the list that is about to be built again.
    if (widget.isOpen && !oldWidget.isOpen && _nearbyDeparturesAllowed) {
      unawaited(_checkLocationPermission());
    }
  }

  @override
  void dispose() {
    _resultsScrollController.dispose();
    super.dispose();
  }

  Future<void> _checkLocationPermission() async {
    final granted = await LocationService.ensurePermission();
    if (!mounted) return;

    if (granted) {
      try {
        final pos = await LocationService.currentPosition();
        if (mounted) {
          setState(() {
            _lastUserLatLng = LatLng(pos.latitude, pos.longitude);
          });
        }
      } catch (e, stackTrace) {
        logCaught(e, stackTrace, name: _kLog, context: 'position for bias');
      }
    }
  }

  /// The rider's choice, once it is known: until the settings have loaded,
  /// a stored "off" would read as the default "on".
  bool get _nearbyDeparturesAllowed {
    final theme = context.read<ThemeProvider>();
    return theme.isInitialized && theme.showNearbyDepartures;
  }

  /// Before a stop is chosen, this screen *is* the stop search.
  ///
  /// The picker's own body is rendered here rather than pushed, and the
  /// keyboard stays down, because the favourites and recents are what you
  /// came for.
  ///
  /// Over a board it opens on the stop that is picked, with the keyboard: the
  /// rider tapped its name to type another.
  Widget _buildStopSearch() {
    return LocationSearchBody(
      // The search over a board is one of its own, not the tab's.
      key: ValueKey(_isChangingStop),
      initialQuery: _selectedStop?.name ?? '',
      bucket: SavedPlacesBucket.timetable,
      type: 'STOP',
      autofocus: _isChangingStop,
      onPicked: _onSuggestionSelected,
      // Off, or with another tab showing, the section is not there at all and
      // nothing near the rider is asked for. Built anew on each opening, so
      // it loads once each time Timetables comes up.
      nearby: widget.isOpen && _nearbyDeparturesAllowed
          ? widget.buildNearby(_lastUserLatLng)
          : null,
    );
  }

  /// Remembers a stop resolved from typed text, which never went through the
  /// search's list and so was not remembered there.
  void _recordSavedPlace(TransitousLocationSuggestion suggestion) {
    unawaited(
      SavedPlacesService.recordSelection(
        bucket: SavedPlacesBucket.timetable,
        suggestion: suggestion,
      ),
    );
  }

  /// The board follows the time as soon as it is picked. Picking the same
  /// time, or Now, again loads it anew.
  Future<void> _pickTime() async {
    final picked = await context.open(
      TimeSelectionOverlay(
        currentSelection: _timeSelection,
        startTz: _tz,
        endTz: _tz,
        // Timetables ask "departures from when", never "arrivals by when".
        showDepartArriveToggle: false,
      ),
    );
    if (picked == null || !mounted) return;
    _timeSelection = picked;
    unawaited(_loadBoard());
  }

  void _applyInitialStop(TransitousLocationSuggestion? initialStop) {
    if (initialStop == null) return;
    _putStop(initialStop);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_loadBoard());
    });
  }

  /// Back closes the stop search opened over the board, then clears the stop,
  /// and only then leaves the tab: a stop's departures are a step into the
  /// tab, not a place of their own.
  void _stepBack() {
    if (_isChangingStop) {
      setState(() => _isChangingStop = false);
      return;
    }
    _clearStop();
  }

  /// Puts the screen back to being the stop search.
  void _clearStop() => setState(() => _putStop(null));

  /// Makes [stop] the picked one, or none. Everything the last one brought
  /// with it goes: its departures, the paging through them, the time picked
  /// for it, and any answer still on its way.
  void _putStop(TransitousLocationSuggestion? stop) {
    _selectedStop = stop;
    _tz = stop?.tz;
    _isChangingStop = false;
    _timeSelection = _nowSelection();
    _emptyBoard(isLoading: stop != null);
  }

  void _emptyBoard({required bool isLoading}) {
    _boardId++;
    _isLoadingStopTimes = isLoading;
    _stopTimesError = null;
    _stopTimes = null;
    _nextPageCursor = null;
    _previousPageCursor = null;
    _isLoadingMore = false;
    _isLoadingPrevious = false;
    _appliedInitialPreviousOffset = false;
  }

  /// Picking a stop is the whole question this screen asks, so answering it
  /// opens the departure board rather than filling a field and waiting.
  ///
  /// The search has already remembered the pick.
  void _onSuggestionSelected(TransitousLocationSuggestion suggestion) {
    setState(() => _putStop(suggestion));
    unawaited(_loadBoard());
  }

  /// Asks for the departures of the picked stop at the picked time.
  Future<void> _loadBoard() async {
    final picked = _selectedStop;
    if (picked == null) return;

    setState(() => _emptyBoard(isLoading: true));
    final boardId = _boardId;
    if (_resultsScrollController.hasClients) {
      _resultsScrollController.jumpTo(0);
    }

    // A pasted coordinate names no stop yet.
    final stop = picked.stopId == null
        ? await _resolveStopFromQuery(picked.name)
        : picked;
    if (!mounted || boardId != _boardId) return;
    final stopId = stop?.stopId;
    if (stop == null || stopId == null) {
      _clearStop();
      showValidationToast(context, 'Please select a stop from the list');
      return;
    }
    if (!identical(stop, picked)) {
      _recordSavedPlace(stop);
      setState(() => _selectedStop = stop);
    }

    _learnZone(stop.tz);
    if (_tz == null && !_timeSelection.isNow) {
      final tz = await PlaceZoneService.soon(stop);
      if (!mounted || boardId != _boardId) return;
      _learnZone(tz);
    }

    try {
      final asked = _timeSelection.isNow ? _nowSelection() : _timeSelection;
      final response = await StopTimesService.fetchStopTimes(
        stopId: stopId,
        n: 20,
        startTime: _startTimeParam,
        arriveBy: _timeSelection.isArriveBy,
      );

      if (!mounted || boardId != _boardId) return;

      // The board says what calls here, and its departures the zone it is in,
      // which a stop picked from the recents list, or remembered before those
      // were, has no other way to learn.
      final tz = response.place?.tz ?? response.stopTimes.firstOrNull?.place.tz;
      unawaited(
        SavedPlacesService.recordStop(
          bucket: SavedPlacesBucket.timetable,
          stopId: stopId,
          modes: response.place?.modes ?? const [],
          tz: tz,
        ),
      );
      if (_learnZone(tz)) return _loadBoard();

      setState(() {
        _searchedTime = asked;
        _stopTimes = deduplicateStopTimes(response.stopTimes);
        _centerIndex = 0;
        _nextPageCursor = _normalizeCursor(response.nextPageCursor);
        _previousPageCursor = _normalizeCursor(response.previousPageCursor);
        _isLoadingStopTimes = false;
      });
      _maybeApplyInitialPreviousOffset();
    } catch (e, stackTrace) {
      // The rider sees the error in place of departures.
      AppLog.error(
        _kLog,
        'Stop times failed to load',
        error: e,
        stackTrace: stackTrace,
      );
      if (!mounted || boardId != _boardId) return;

      // Recorded rather than toasted: a toast leaves the body with no
      // departures and nothing to say, so it falls back to the picker and the
      // rider sees a second search field under the stop they just chose.
      setState(() {
        _isLoadingStopTimes = false;
        _stopTimesError = 'Failed to load stop times';
      });
    }
  }

  Future<TransitousLocationSuggestion?> _resolveStopFromQuery(
    String query,
  ) async {
    if (query.trim().length < 3) return null;
    try {
      final results = await TransitousGeocodeService.fetchSuggestions(
        text: query,
        type: 'STOP',
        placeBias: _lastUserLatLng,
      );
      return results.firstOrNull;
    } catch (e, stackTrace) {
      logCaught(e, stackTrace, name: _kLog, context: 'resolving a typed stop');
      return null;
    }
  }

  Future<void> _loadMore() async {
    final stopId = _selectedStop?.stopId;
    if (_isLoadingMore || _nextPageCursor == null || stopId == null) return;

    final boardId = _boardId;
    setState(() {
      _isLoadingMore = true;
    });

    try {
      final response = await StopTimesService.fetchStopTimes(
        stopId: stopId,
        n: StopTimesService.defaultPageSize,
        pageCursor: _nextPageCursor,
        startTime: _startTimeParam,
        arriveBy: _timeSelection.isArriveBy,
      );

      if (!mounted || boardId != _boardId) return;

      setState(() {
        _stopTimes = deduplicateStopTimes([
          ...?_stopTimes,
          ...response.stopTimes,
        ]);
        _nextPageCursor = _normalizeCursor(response.nextPageCursor);
        _previousPageCursor = _normalizeCursor(
          response.previousPageCursor ?? _previousPageCursor,
        );
        _isLoadingMore = false;
      });
    } catch (e, stackTrace) {
      logShownFailure(
        e,
        stackTrace,
        name: _kLog,
        context: 'loading later times',
      );
      if (!mounted || boardId != _boardId) return;

      setState(() {
        _isLoadingMore = false;
      });

      showValidationToast(context, 'Failed to load more stop times');
    }
  }

  Future<void> _loadPrevious() async {
    final stopId = _selectedStop?.stopId;
    if (_isLoadingPrevious || !_hasPreviousPage || stopId == null) return;

    final boardId = _boardId;
    setState(() {
      _isLoadingPrevious = true;
    });

    try {
      final response = await StopTimesService.fetchStopTimes(
        stopId: stopId,
        n: StopTimesService.defaultPageSize,
        pageCursor: _previousPageCursor,
        startTime: _startTimeParam,
        arriveBy: _timeSelection.isArriveBy,
      );

      if (!mounted || boardId != _boardId) return;

      final oldLength = _stopTimes?.length ?? 0;
      final combined = deduplicateStopTimes([
        ...response.stopTimes,
        ...?_stopTimes,
      ]);
      final addedCount = combined.length - oldLength;

      setState(() {
        _stopTimes = combined;
        _centerIndex += addedCount;
        _previousPageCursor = _normalizeCursor(response.previousPageCursor);
        _isLoadingPrevious = false;
      });
    } catch (e, stackTrace) {
      logShownFailure(
        e,
        stackTrace,
        name: _kLog,
        context: 'loading earlier times',
      );
      if (!mounted || boardId != _boardId) return;

      setState(() {
        _isLoadingPrevious = false;
      });

      showValidationToast(context, 'Failed to load previous stop times');
    }
  }

  void _maybeApplyInitialPreviousOffset() {
    if (_appliedInitialPreviousOffset) return;
    if (!_hasPreviousPage) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      scrollToSeePrevious(_resultsScrollController);
      _appliedInitialPreviousOffset = true;
    });
  }

  /// The chosen stop and the time its departures are from, each a button to
  /// change it.
  ///
  /// Only once a stop is chosen. Before that this screen is the stop search
  /// itself, and a second field above the first would be a duplicate of it.
  Widget _buildStopControls(TransitousLocationSuggestion stop) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _StopField(
          stopName: stop.name,
          onTap: () => setState(() => _isChangingStop = true),
          onClear: _clearStop,
        ),
        const SizedBox(height: 12),
        MergeSemantics(
          child: Semantics(
            button: true,
            label: 'Departures from',
            child: PillButton(
              onTap: () => unawaited(_pickTime()),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(UiIcons.timeOfDay, size: 16, color: AppColors.black),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      _timeSelection.toDisplayString(
                        tz: _tz,
                        now: widget.clock(),
                      ),
                      style: TextFormats.subheadline.copyWith(
                        color: AppColors.black,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Shown in place of the departures when a load failed, so the chosen stop
  /// stays chosen and the failure is something the rider can act on.
  Widget _buildStopTimesError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ErrorNotice(message: _stopTimesError!, onRetry: _loadBoard),
      ),
    );
  }

  /// The day of the departure at [index], where it is the first listed on it.
  Widget? _dayDivider(List<StopTime> stopTimes, int index) {
    final day = dayStartedBy(stopTimes, index);
    if (day == null) return null;
    return Padding(
      // Level with what is on the cards under it.
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: DateLabel.divider(day.at, tz: day.tz),
    );
  }

  Widget _buildStopTimeTile(StopTime stopTime) {
    return GestureDetector(
      onTap: () {
        context.open(ConnectionInfoScreen(tripId: stopTime.tripId));
      },
      child: _StopTimeCard(stopTime: stopTime),
    );
  }

  Widget _buildLoadingSkeleton() {
    return const SkeletonList(
      itemCount: 8,
      itemHeight: 80,
      listPadding: EdgeInsets.only(left: 20, right: 20, top: 12, bottom: 96),
      itemMargin: EdgeInsets.only(bottom: 12),
      borderRadius: BorderRadius.all(Radius.circular(14)),
    );
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();

    final stop = _selectedStop;
    return BackStep(
      enabled: widget.isOpen,
      canStepBack: stop != null,
      onStepBack: _stepBack,
      child: AppScreen.tab(
        icon: UiIcons.timetables,
        title: 'Timetables',
        subtitle: 'Stop departures & arrivals',
        scrollable: false,
        padding: EdgeInsets.zero,
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (stop != null)
              // Kept while another stop is searched for, so back finds it as
              // it was, scrolled to where it was.
              Offstage(offstage: _isChangingStop, child: _buildBoard(stop)),
            if (stop == null || _isChangingStop) _buildStopSearch(),
          ],
        ),
      ),
    );
  }

  Widget _buildBoard(TransitousLocationSuggestion stop) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: _buildStopControls(stop),
      ),
      ?_otherDayNotice(),
      Expanded(child: _buildDepartures()),
    ],
  );

  /// Over departures that are all for another day than the one asked for, or
  /// in place of any; null when there are some on that day.
  Widget? _otherDayNotice() {
    final asked = _searchedTime;
    final stopTimes = _stopTimes;
    if (asked == null || stopTimes == null) return null;
    final nearest = nearestOnOtherDay(
      asked,
      stopTimes.map(departureKey).nonNulls,
      tz: _tz,
    );
    if (nearest == null && stopTimes.isNotEmpty) return null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        _kResultsHorizontalPadding,
        0,
        _kResultsHorizontalPadding,
        12,
      ),
      child: OtherDayNotice(
        asked: asked,
        nearest: nearest,
        tz: _tz,
        things: 'departures',
      ),
    );
  }

  /// The chosen stop's departures, or what happened fetching them.
  Widget _buildDepartures() {
    if (_stopTimesError != null) return _buildStopTimesError();
    final stopTimes = _stopTimes;
    if (_isLoadingStopTimes || stopTimes == null) {
      return _buildLoadingSkeleton();
    }
    return BidirectionalPagedList<StopTime>(
      controller: _resultsScrollController,
      centerKey: _centerKey,
      items: stopTimes,
      centerIndex: _centerIndex,
      itemBuilder: _buildStopTimeTile,
      headingBuilder: (i) => _dayDivider(stopTimes, i),
      hasPrevious: _hasPreviousPage,
      hasNext: _hasNextPage,
      isLoadingPrevious: _isLoadingPrevious,
      isLoadingNext: _isLoadingMore,
      onLoadPrevious: _loadPrevious,
      onLoadNext: _loadMore,
      padding: const EdgeInsets.symmetric(
        horizontal: _kResultsHorizontalPadding,
      ),
      trailingExtent: _kResultsBottomSpacing,
    );
  }
}

/// The stop a board is for, drawn as the search field it opens on a tap, with
/// the cross that clears it.
class _StopField extends StatelessWidget {
  const _StopField({
    required this.stopName,
    required this.onTap,
    required this.onClear,
  });

  final String stopName;
  final VoidCallback onTap;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final iconColor = AppColors.black.withValues(alpha: 0.4);
    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.hairline),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              hint: 'Change stop',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 16, 0, 16),
                  child: Row(
                    children: [
                      Icon(UiIcons.search, size: 20, color: iconColor),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          stopName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextFormats.callout.copyWith(
                            color: AppColors.black,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Semantics(
            button: true,
            label: 'Clear stop',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onClear,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
                child: Icon(UiIcons.close, size: 20, color: iconColor),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StopTimeCard extends StatelessWidget {
  const _StopTimeCard({required this.stopTime});

  final StopTime stopTime;

  @override
  Widget build(BuildContext context) {
    final routeColor = lineColorOrAccent(context, stopTime.routeColor);
    final routeTextColor = onLineColorOrAccent(
      stopTime.routeColor,
      stopTime.routeTextColor,
    );

    final modeIcon = getLegIcon(stopTime.mode);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.hairline),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(
              modeIcon,
              size: 24,
              color: AppColors.black.withValues(alpha: 0.4),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  RouteBadgePill(
                    label: stopTime.displayName,
                    background: routeColor,
                    foreground: routeTextColor,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 6,
                    ),
                    format: TextFormats.subheadlineMedium,
                    minWidth: RouteBadgePill.stackedMinWidth,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    stopTime.headsign,
                    style: AppText.listTitle,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  GtfsFieldsRow(
                    fields: {
                      'trip': stopTime.tripId,
                      'stop': stopTime.place.stopId,
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                DelayedTime.end(
                  ReportedTime.from(
                    stopTime.place.arrival,
                    stopTime.place.scheduledArrival,
                    isLive: stopTime.realTime,
                    tz: stopTime.place.tz,
                  ),
                  label: 'Arr',
                  isArrival: true,
                ),
                const SizedBox(height: 4),
                DelayedTime.end(
                  ReportedTime.from(
                    stopTime.place.departure,
                    stopTime.place.scheduledDeparture,
                    isLive: stopTime.realTime,
                    tz: stopTime.place.tz,
                  ),
                  label: 'Dep',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
