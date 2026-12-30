import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../theme/ui_icons.dart';
import '../../models/itinerary.dart';
import '../../navigation/routes.dart';
import '../../providers/journey_locks_controller.dart';
import '../../theme/app_colors.dart';
import '../../utils/duration_formatter.dart';
import '../../utils/haptics.dart';
import '../../utils/arrive_by.dart';
import '../../utils/journey_graph.dart';
import '../../utils/journey_starts.dart';
import '../../utils/journey_trouble.dart';
import '../../utils/result_marks.dart';
import '../../utils/ride_match.dart';
import '../../utils/station_names.dart';
import '../../utils/still_works.dart';
import '../buttons/app_button.dart';
import '../empty_state.dart';
import 'catch_from_sheet.dart';
import 'journey_graph_view.dart';
import '../../models/saved_journey.dart';
import '../../models/saved_trip.dart';
import '../../services/saved_trips_service.dart';
import '../../utils/time_utils.dart';
import '../../utils/trip_ways.dart';
import '../save_trip_button.dart';
import '../buttons/retry_link.dart';
import '../sheet_option.dart';
import '../date_label.dart';
import '../../utils/app_log.dart';
import '../../theme/text_formats.dart';

const String _kLog = 'JourneyGraph';

/// How often the "now" line moves.
const Duration _kClockTick = Duration(minutes: 1);

/// The results of a search as a [JourneyGraphView], with the locks set on
/// it and a button to open the selected result.
///
/// What is locked, and the searches that starts, live in [controller],
/// shared with the results list. Without locks it shows [results], the
/// screen's own.
class JourneyGraphPanel extends StatefulWidget {
  const JourneyGraphPanel({
    super.key,
    required this.controller,
    required this.results,
    required this.onOpen,
    this.markResults = true,
    this.opening,
    this.arriveBy,
    this.arriveByTz,
    this.now,
    this.onLoadEarlier,
    this.onLoadLater,
    this.loadingEarlier = false,
    this.loadingLater = false,
    this.showCopyData = false,
    this.overlay,
    this.fromName,
    this.toName,
    this.onRideDetails,
  });

  final JourneyLocksController controller;

  /// The places searched for, to name saved trips by.
  final String? fromName;
  final String? toName;

  /// Opens a ride's details (Connection info), from its sheet.
  final ValueChanged<Leg>? onRideDetails;

  /// What the search found, before anything is locked.
  final List<Itinerary> results;

  final ValueChanged<Itinerary> onOpen;

  /// Whether [results] are a search's, and so have what each is best at
  /// marked. What a lock finds always has.
  final bool markResults;

  /// The one of [results] selected first; the best of them when null.
  final Itinerary? opening;

  /// See [JourneyGraphView.arriveBy].
  final DateTime? arriveBy;
  final String? arriveByTz;

  /// The clock, for drafts and tests; the real one when null.
  final DateTime Function()? now;

  /// Loads the results before or after [results], when there are any.
  /// While locked, the locks' own search pages instead.
  final VoidCallback? onLoadEarlier;
  final VoidCallback? onLoadLater;
  final bool loadingEarlier;
  final bool loadingLater;

  /// See [JourneyGraphView.showCopyData].
  final bool showCopyData;

  /// Floats over the bottom of the graph, just above the open button: a
  /// warning about [results]. Hidden while locked, since the locks' own
  /// results are shown then.
  final Widget? overlay;

  @override
  State<JourneyGraphPanel> createState() => _JourneyGraphPanelState();
}

class _JourneyGraphPanelState extends State<JourneyGraphPanel> {
  JourneyLocksController get _controller => widget.controller;

  /// What [_graph] was built from, to tell when to build it again.
  List<Itinerary>? _shown;
  late JourneyGraph _graph;
  int _selected = 0;
  late DateTime _now;
  Timer? _clock;

  DateTime _readClock() => widget.now?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _now = _readClock();
    _clock = Timer.periodic(_kClockTick, (_) {
      if (mounted) setState(() => _now = _readClock());
    });
    _controller.addListener(_changed);
    _rebuildGraph();
  }

  @override
  void didUpdateWidget(JourneyGraphPanel old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
    }
    _rebuildGraph();
  }

  @override
  void dispose() {
    _clock?.cancel();
    _controller.removeListener(_changed);
    super.dispose();
  }

  void _changed() => setState(_rebuildGraph);

  /// Rebuilt only when what is shown changes, so the view keeps its zoom
  /// and scroll across a change of selection.
  ///
  /// Not filtered by the locks: a via stop may be passed without stopping,
  /// and the planner has already kept to it.
  void _rebuildGraph() {
    final shown = _controller.results ?? widget.results;
    // The list grows a page at a time in place.
    if (identical(shown, _shown) && shown.length == _graph.itineraries.length) {
      return;
    }
    // A page more keeps the same result selected. There is none in an empty
    // graph, which leaves out journeys without a ride.
    final chosen = _shown == null
        ? null
        : _graph.itineraries.elementAtOrNull(_selected);
    _shown = shown;
    _graph = JourneyGraph.build(shown);
    _savedIds = null;
    final kept = chosen == null ? -1 : _graph.itineraries.indexOf(chosen);
    _selected = kept >= 0 ? kept : _openingColumn(shown);
  }

  /// The column selected first of [shown]. The graph orders by departure, so
  /// the best one need not be the first: ways to catch a ride open on the
  /// default way, which [catchRide] puts first, and a search by arrival on
  /// its best fit. Backups open on one that is another way than the journey
  /// backed up, so that saving what is selected gives one: without the train
  /// that journey goes on by, which is the one that may be missed, if any does.
  int _openingColumn(List<Itinerary> shown) {
    final columns = _graph.itineraries;
    if (_controller.catching != null) return _columnOf(shown.firstOrNull);
    if (_controller.lock case final lock?) {
      final others = _othersThan(lock.itinerary, columns);
      final next = lock.ridesOn.firstOrNull;
      final withoutNext = [
        for (final way in others)
          if (next == null || !takesTrainOf(way, next)) way,
      ];
      final backups = withoutNext.isEmpty ? others : withoutNext;
      return _columnOf(_bestFit(backups) ?? backups.firstOrNull);
    }
    return _columnOf(widget.opening ?? _bestFit(columns));
  }

  /// [journey]'s column; the first when it has none.
  int _columnOf(Itinerary? journey) {
    final column = journey == null ? 0 : _graph.itineraries.indexOf(journey);
    return column < 0 ? 0 : column;
  }

  /// The best of [journeys] for the time to arrive by; null without one.
  Itinerary? _bestFit(List<Itinerary> journeys) => switch (widget.arriveBy) {
    final by? => bestFit(journeys, by: by),
    null => null,
  };

  /// Those of [found] that are another journey than [own], which a search on
  /// from one of its changes finds again.
  static List<Itinerary> _othersThan(Itinerary own, List<Itinerary> found) => [
    for (final way in found)
      if (!isSameRun(own, way)) way,
  ];

  /// What to say when a lock's search found no other way: without it, the
  /// same single journey comes back and the rider can't tell whether it
  /// searched at all.
  static String? _nothingNew(JourneyLocksController controller) {
    if (controller.searching || controller.problem != null) return null;
    final found = controller.results;
    if (found == null || found.isEmpty) return null;
    if (controller.lock case final lock?) {
      final station = shortStationName(lock.upTo.to.name);
      if (_othersThan(lock.itinerary, found).isEmpty) {
        return 'No other way on from $station found';
      }
      return found.length == 1 ? 'Only one way on from $station' : null;
    }
    if (found.length != 1) return null;
    if (controller.catching case final target?) {
      return 'No other way to ${target.upTo.displayName ?? 'this ride'} found';
    }
    return null;
  }

  /// A ride's actions, in a sheet: a tap no longer starts a search by
  /// itself, so focusing a journey and acting on it are two separate taps.
  void _tapRide(GraphRide ride) {
    Haptics.lightTick();
    if (ride.keys.any(_controller.locks.rideKeys.contains)) {
      return _controller.unlockRide();
    }
    final itinerary = _graph.itineraries[_selected];
    // The selected result's own ride: the bar may be the same train
    // boarded elsewhere by the results beside it.
    final leg = ride.legOf(_selected);
    final name = leg.displayName ?? leg.routeShortName ?? 'Ride';
    final alighting = shortStationName(leg.to.name);
    final towards = 'to ${leg.headsign ?? alighting}';
    unawaited(
      showActionSheet(
        context,
        ActionSheet(
          leading: SheetLineBadge(leg),
          title: towards,
          subtitle:
              '${formatTime(leg.startTime, tz: leg.from.tz)} '
              '${shortStationName(leg.from.name)} – '
              '${formatTime(leg.endTime, tz: leg.to.tz)} $alighting',
          label: 'Ride actions',
          options: [
            SheetOption(
              icon: UiIcons.waysToCatch,
              turnIcon: true,
              title: 'Ways to catch $name',
              subtitle:
                  'Keeps this ride and what comes after, finds other '
                  'ways to it',
              onTap: () => unawaited(_catch(itinerary, leg)),
            ),
            // Off the last ride only a walk is left: nothing to back up.
            if (!isLastRide(itinerary, leg))
              SheetOption(
                icon: UiIcons.backup,
                turnIcon: true,
                title: 'Backup from $alighting',
                subtitle:
                    'Keeps this journey up to $alighting, finds other '
                    'ways on',
                onTap: () {
                  _controller.lockRide(itinerary, leg);
                },
              ),
            if (widget.onRideDetails case final details?)
              SheetOption(
                icon: UiIcons.info,
                title: 'Ride details',
                subtitle: 'Every stop, and what is known about it today',
                onTap: () {
                  AppLog.info(_kLog, 'Ride details');
                  details(leg);
                },
              ),
          ],
        ),
      ),
    );
  }

  /// Ways to [ride] of [itinerary], from where the journeys shown start:
  /// where the rider picks when that is more than one place.
  ///
  /// From where the search starts when they all start there, or none
  /// starts anywhere else than where [ride] is boarded. One place that is
  /// not where the search starts (a plan's own, or one picked before) is
  /// searched from without asking, and named.
  Future<void> _catch(Itinerary itinerary, Leg ride) async {
    final starts = _catchStarts(ride);
    final only = starts.length == 1 ? starts.single : null;
    if (starts.isEmpty ||
        (only != null && only.start.isAtPlace(_controller.query().from))) {
      return _controller.catchRide(itinerary, ride);
    }
    final picked =
        only ?? await context.open(CatchFromSheet(ride: ride, starts: starts));
    if (picked == null || !mounted) return;
    // Picked where the search starts anyway: nothing to name or move.
    if (picked.start.isAtPlace(_controller.query().from)) {
      return _controller.catchRide(itinerary, ride);
    }
    _controller.catchRide(
      itinerary,
      ride,
      from: picked.start.plannerPlace,
      fromName: picked.name,
    );
  }

  /// The places [ride] could be caught from, the focused journey's start
  /// first. One a journey boards [ride] at is not among them: there is no
  /// way to it to find from there.
  List<CatchFrom> _catchStarts(Leg ride) {
    final journeys = _graph.itineraries;
    final starts = journeyStarts(journeys, first: _selected);
    final saved = SavedTripsService.savedTripsListenable.value;
    final letters = _planLetters(saved);
    return [
      for (final start in starts)
        if (!start.isAt(ride.from))
          CatchFrom(
            start,
            name: startName(
              start,
              journeys,
              savedName: (i) => switch (_savedAs(saved, i)) {
                // A part of a plan starts somewhere along it.
                final journey? when journey.isWhole => journey.plan.fromName,
                _ => null,
              },
            ),
            note: startNote(start, selected: _selected, letters: letters),
          ),
    ];
  }

  /// A station's actions: going via it, and a backup from it when the
  /// focused journey gets there by a ride.
  void _tapStation(GraphStation station) {
    Haptics.lightTick();
    if (_controller.locks.stationKeys.contains(station.key)) {
      return _controller.toggleStation(station);
    }
    final itinerary = _graph.itineraries[_selected];
    final arriving = itinerary.legs
        .where(
          (leg) =>
              leg.isRide &&
              GraphStation.of(leg, arriving: true).key == station.key,
        )
        .firstOrNull;
    // Where the last ride gets in, only a walk is left to back up.
    final backup = arriving != null && !isLastRide(itinerary, arriving)
        ? arriving
        : null;
    final name = shortStationName(station.name);
    unawaited(
      showActionSheet(
        context,
        ActionSheet(
          // Short, as the actions under it name it.
          title: name,
          label: 'Station actions',
          subtitle: arriving == null
              ? null
              : '${arriving.displayName ?? 'The ride'} gets in at '
                    '${formatTime(arriving.endTime, tz: arriving.to.tz)}',
          options: [
            SheetOption(
              icon: UiIcons.viaStop,
              title: 'Go via $name',
              subtitle: 'Only journeys through this station',
              onTap: () {
                _controller.toggleStation(station, on: itinerary);
              },
            ),
            if (backup != null)
              SheetOption(
                icon: UiIcons.backup,
                turnIcon: true,
                title: 'Backup from here',
                subtitle:
                    'Keeps this journey up to $name, finds other '
                    'ways on',
                onTap: () {
                  _controller.lockRide(itinerary, backup);
                },
              ),
          ],
        ),
      ),
    );
  }

  /// The id each column would be saved under, worked out once per graph:
  /// it parses the journey.
  List<String?>? _savedIds;
  List<String?> get _ids => _savedIds ??= [
    for (final itinerary in _graph.itineraries) SavedTrip.idOf(itinerary),
  ];

  /// How the journey in column [i] is among [saved].
  SavedJourney? _savedAs(List<SavedTrip> saved, int i) =>
      SavedJourney.find(saved, _ids[i], _graph.itineraries[i]);

  /// Saved results by column: their letter, or '' for a trip on its own. One
  /// saved joined on to a plan goes by that plan, as on the save button.
  Map<int, String> _planLetters(List<SavedTrip> saved) {
    if (saved.isEmpty) return const {};
    return {
      for (var i = 0; i < _graph.itineraries.length; i++)
        if (_savedAs(saved, i) case final journey?)
          i: journey.plan.letter ?? '',
    };
  }

  /// What is wrong with each column's journey, by the clock.
  Map<int, JourneyTrouble> _troubles(List<SavedTrip> saved) => {
    for (final (i, journey) in _graph.itineraries.indexed)
      i: _troubleOf(journey, saved.isEmpty ? null : _savedAs(saved, i)),
  };

  /// A plan has what its card and its itinerary have: what the rider said of
  /// it, and what the trip's other plans still make of it. Any other journey
  /// stands alone.
  JourneyTrouble _troubleOf(Itinerary journey, SavedJourney? savedAs) {
    final saved = savedAs != null && savedAs.isWhole ? savedAs : null;
    final isOver =
        saved?.group.isPastAt(_now) ?? journey.endTime.isBefore(_now);
    if (isOver) return JourneyTrouble.none;
    final taken = saved?.plan.ridesTakenAnyway ?? const <String>{};
    final alone = JourneyTrouble.of(journey, now: _now, takenAnyway: taken);
    if (saved == null || !saved.group.hasPlans || alone.broken == null) {
      return alone;
    }
    final trip = TripWays(saved.group.plans, open: journey, openAs: saved.plan);
    return JourneyTrouble.of(
      journey,
      now: _now,
      takenAnyway: taken,
      instead: soonestArrival(trip, now: _now),
    );
  }

  /// What the ways on from [lock] are for: off the last ride there is nothing
  /// to back up, so there the journey is taken further.
  static String _searchedFrom(RideLock lock) {
    final station = shortStationName(lock.upTo.to.name);
    return isLastRide(lock.itinerary, lock.upTo)
        ? 'Onward from $station'
        : 'Backups from $station';
  }

  @override
  Widget build(BuildContext context) {
    final graph = _graph;
    if (graph.itineraries.isEmpty) {
      return Center(child: EmptyState(title: 'No routes found.'));
    }
    final chosen = graph.itineraries[_selected];
    final controller = _controller;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (controller.isLocked ||
            controller.searching ||
            controller.problem != null)
          _LockRow(
            chips: [
              if (controller.catching case final target?)
                _LockChip(
                  label: [
                    'Ways to catch ${target.upTo.displayName ?? 'this ride'}',
                    if (controller.catchingFrom case final from?)
                      fromPlace(from),
                  ].join(' '),
                  icon: UiIcons.waysToCatch,
                  turnIcon: true,
                  onRemove: () {
                    Haptics.lightTick();
                    controller.unlockRide();
                  },
                ),
              if (controller.lock case final lock?)
                _LockChip(
                  label: _searchedFrom(lock),
                  icon: UiIcons.backup,
                  turnIcon: true,
                  onRemove: () {
                    Haptics.lightTick();
                    controller.unlockRide();
                  },
                ),
              for (final station in controller.stations)
                _LockChip(
                  label: 'Via ${shortStationName(station.name)}',
                  icon: UiIcons.viaStop,
                  onRemove: () {
                    Haptics.lightTick();
                    controller.toggleStation(station);
                  },
                ),
            ],
            searching: controller.searching,
            problem: controller.problem,
            onRetry: controller.canRetry ? controller.retry : null,
            note: _nothingNew(controller),
          ),
        Expanded(
          child: ValueListenableBuilder<List<SavedTrip>>(
            valueListenable: SavedTripsService.savedTripsListenable,
            builder: (context, saved, _) =>
                _withOverlay(_buildGraphView(graph, controller, saved)),
          ),
        ),
        if (controller.catching case final target?)
          if (catchCaption(chosen, target.upTo) case final caption?)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                caption,
                maxLines: 2,
                style: TextFormats.footnote.copyWith(
                  color: AppColors.black.withValues(alpha: 0.75),
                ),
              ),
            ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: DateLabel(
            chosen.startTime,
            tz: chosen.startTz,
            end: chosen.endTime,
            endTz: chosen.endTz,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          // One height for both buttons, which each fill it: side by side,
          // they read as one bar.
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Fixed, so Open keeps its width as the label changes
                // between "Save", "Save as Plan D" and "Plan D ✓".
                SizedBox(
                  width: 176,
                  // On a saved trip's plans too: a journey found there is
                  // saved as another plan of it, and a plan is removed with
                  // Undo, so every journey picked can be kept.
                  child: SaveTripButton.labelled(
                    // One per journey, so a save in flight stays with it.
                    key: ValueKey(chosen),
                    itinerary: chosen,
                    fromName: widget.fromName,
                    toName: widget.toName,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: AppButton.primary(
                    label: 'Open · ${formatDuration(chosen.duration)}',
                    onTap: () {
                      AppLog.info(
                        _kLog,
                        'Opened journey ${_selected + 1} of '
                        '${graph.itineraries.length}',
                      );
                      widget.onOpen(chosen);
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildGraphView(
    JourneyGraph graph,
    JourneyLocksController controller,
    List<SavedTrip> saved,
  ) {
    return AnimatedOpacity(
      opacity: controller.searching ? 0.5 : 1,
      duration: const Duration(milliseconds: 150),
      child: JourneyGraphView(
        graph: graph,
        selected: _selected,
        onSelect: (i) {
          AppLog.debug(_kLog, 'Focused journey ${i + 1}');
          setState(() => _selected = i);
        },
        locks: controller.locks,
        onStationTap: _tapStation,
        onRideTap: _tapRide,
        now: _now,
        onLoadEarlier: controller.isLocked
            ? (controller.hasEarlier ? controller.loadEarlier : null)
            : widget.onLoadEarlier,
        onLoadLater: controller.isLocked
            ? (controller.hasLater ? controller.loadLater : null)
            : widget.onLoadLater,
        loadingEarlier: controller.isLocked
            ? controller.loadingEarlier
            : widget.loadingEarlier,
        loadingLater: controller.isLocked
            ? controller.loadingLater
            : widget.loadingLater,
        showCopyData: widget.showCopyData,
        planLetters: _planLetters(saved),
        troubles: _troubles(saved),
        arriveBy: widget.arriveBy,
        arriveByTz: widget.arriveByTz,
        marks: widget.markResults || controller.results != null
            ? ResultMarks.of(graph.itineraries, now: _now)
            : ResultMarks.none,
      ),
    );
  }

  /// Always a stack, so the graph keeps its zoom and scroll when the
  /// overlay comes or goes.
  Widget _withOverlay(Widget graph) {
    final overlay = _controller.results == null ? widget.overlay : null;
    return Stack(
      children: [
        Positioned.fill(child: graph),
        if (overlay != null)
          Positioned(left: 16, right: 16, bottom: 0, child: overlay),
      ],
    );
  }
}

class _LockRow extends StatelessWidget {
  const _LockRow({
    required this.chips,
    required this.searching,
    required this.problem,
    this.onRetry,
    this.note,
  });

  final List<Widget> chips;
  final bool searching;
  final String? problem;

  /// Searches again, offered beside a [problem] that may pass.
  final VoidCallback? onRetry;

  /// A quiet word on what the search found, when there is one to say.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final problem = this.problem;
    final muted = AppColors.black.withValues(alpha: 0.6);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ...chips,
          if (searching)
            Text(
              'Searching…',
              style: TextFormats.caption.copyWith(color: muted),
            )
          else if (problem != null) ...[
            Text(
              problem,
              style: TextFormats.caption.copyWith(color: AppColors.disrupted),
            ),
            if (onRetry case final retry?) RetryLink(onTap: retry),
          ] else if (note case final note?)
            Text(note, style: TextFormats.caption.copyWith(color: muted)),
        ],
      ),
    );
  }
}

class _LockChip extends StatelessWidget {
  const _LockChip({
    required this.label,
    required this.icon,
    required this.onRemove,
    this.turnIcon = false,
  });

  final String label;
  final IconData icon;
  final bool turnIcon;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onRemove,
      child: Semantics(
        button: true,
        label: '$label, tap to remove',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: AppColors.accentWash(accent),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              RotatedBox(
                quarterTurns: turnIcon ? 2 : 0,
                child: Icon(icon, size: 12, color: accent),
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextFormats.caption.copyWith(color: accent),
                ),
              ),
              const SizedBox(width: 6),
              Icon(UiIcons.close, size: 12, color: accent),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the picked journey does around a ride being caught, in one line:
/// "S7 › 9 min change › ICE 91 › 4", with "…" for rides left out. Null
/// when the ride isn't on it.
String? catchCaption(Itinerary journey, Leg ride) {
  final rides = [
    for (final leg in journey.legs)
      if (leg.isRide) leg,
  ];
  final key = GraphRide.keyOf(ride);
  final at = rides.indexWhere((leg) => GraphRide.keyOf(leg) == key);
  if (at < 0) return null;
  String name(Leg leg) => leg.displayName ?? leg.routeShortName ?? 'ride';
  final after = rides.length - at - 1;
  final parts = <String>[
    if (at > 1) '…',
    if (at > 0) ...[
      name(rides[at - 1]),
      '${rides[at].startTime.difference(rides[at - 1].endTime).inMinutes} '
          'min change',
    ],
    name(rides[at]),
    if (after > 1) '…',
    if (after > 0) name(rides.last),
  ];
  return parts.join(' › ');
}
