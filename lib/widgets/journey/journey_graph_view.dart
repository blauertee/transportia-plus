import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../models/itinerary.dart';
import '../../theme/app_colors.dart';
import '../../utils/color_utils.dart';
import '../../utils/duration_formatter.dart';
import '../../utils/journey_colors.dart';
import '../../utils/hyphenation.dart';
import '../../utils/journey_graph.dart';
import '../../utils/leg_helper.dart';
import '../../utils/station_names.dart';
import '../../utils/time_utils.dart';
import '../plan_letter_tag.dart';
import '../../theme/text_formats.dart';

/// Room left of the first column for the hour labels.
const double _kAxisWidth = 44;

const double _kBarWidth = 44;
const double _kBarRadius = 6;

/// Station names are cut to this many characters, so the widest label is
/// known before laying out the columns.
const int _kMaxStationChars = 12;

/// Room kept between anything in one column and anything beside it at the
/// same time in the next: bars, station names, badges and arrivals.
const double _kSideMargin = 8;

/// Room kept between two durations in the header.
const double _kHeaderGap = 14;

/// Room right of the last column.
const double _kRightPad = 8;

/// The time hung under each result's last ride.
const double _kArrivalWidth = 40;
const double _kArrivalHeight = 32;

/// The time over each result's first ride.
const double _kDepartureHeight = 16;

/// The circle where a result sets off or gets in on foot, by bike or by
/// car.
const double _kStartNodeSize = 22;

/// Room between a street leg and the time it takes, written beside it.
const double _kStreetTimeGap = 6;

/// The line the time a street leg takes is written on.
const double _kStreetTimeHeight = 14;

TextStyle get _streetTimeStyle =>
    TextFormats.tiny.copyWith(color: AppColors.muted);

TextStyle get _durationStyle =>
    TextFormats.tiny.copyWith(color: AppColors.black);

/// Room a plan's tag takes beside a duration in the header, gap included.
const double _kPlanTagRoom = 17;

/// The row of journey durations above the columns.
const double _kHeaderHeight = 24;

/// Space above the first departure and below the last arrival, for the
/// labels that hang off either end.
const double _kTopPad =
    _kDepartureHeight + _kStartNodeSize / 2 + _StationMarker.labelHeight + 14;
const double _kBottomPad = 44 + _StationMarker.labelHeight;

/// Zoom bounds, in pixels per minute: from a whole day on one screen to a
/// few minutes filling it.
const double _kMinZoom = 0.2;
const double _kMaxZoom = 12;

/// Below this, two fingers count as side by side, and their vertical
/// distance says nothing about zoom.
const double _kMinPinchSpan = 24;

/// The least room between two time labels on the axis.
const double _kMinLabelGap = 28;

/// The steps the axis may label, finest first.
const List<int> _kLabelMinutes = [10, 15, 30, 60, 120, 180, 360];

/// How far everything off the selected result fades: still readable, so the
/// other options stay one tap away, but clearly behind the selected one.
const double _kUnselectedOpacity = 0.35;

/// How far the graph has to be pulled past its left or right edge to load
/// the results before or after it.
const double _kPullToLoad = 64;

/// Every change is drawn in this one colour: a change is no service, and a
/// spline in a line's colour would read as more of that line.
const Color _kChangeColor = kStreetLegColor;

/// The results of one search as a graph: a column per result, ordered by
/// departure, time running down. A ride several results side by side share
/// is drawn once, centred across their columns, and changes are splines
/// between rides.
///
/// One result is always [selected]; everything else fades. Tapping anything
/// off the selected result selects a result through it. Tapping a station or
/// a ride on the selected result locks it; what a lock does is up to the
/// caller.
///
/// Time is linear and zooms vertically with two fingers. It opens at the
/// zoom where the first result to arrive fits the height it is given; where
/// a ride or a change is then too short for its text, the scale stretches
/// that stretch alone and the axis marks it as not to scale.
///
/// Pulled past its left edge it asks for earlier results with
/// [onLoadEarlier], and past its right edge for later ones with
/// [onLoadLater]. When they come, it keeps its zoom, and keeps what was on
/// screen where it was.
class JourneyGraphView extends StatefulWidget {
  const JourneyGraphView({
    super.key,
    required this.graph,
    required this.selected,
    required this.onSelect,
    this.locks = const JourneyLocks(),
    this.onStationTap,
    this.onRideTap,
    this.now,
    this.onLoadEarlier,
    this.onLoadLater,
    this.loadingEarlier = false,
    this.loadingLater = false,
    this.showCopyData = false,
    this.planLetters = const {},
  });

  final JourneyGraph graph;

  /// Results already saved, by column: the plan's letter, or '' for a trip
  /// saved on its own. Shown beside the column's duration, so saving one
  /// marks it where it is.
  final Map<int, String> planLetters;

  /// Index into [JourneyGraph.itineraries].
  final int selected;
  final ValueChanged<int> onSelect;
  final JourneyLocks locks;
  final ValueChanged<GraphStation>? onStationTap;
  final ValueChanged<GraphRide>? onRideTap;

  /// Where the "now" line goes; the clock when null. Drawn only while the
  /// results are under way.
  final DateTime? now;

  /// Null when there are no results that way.
  final VoidCallback? onLoadEarlier;
  final VoidCallback? onLoadLater;
  final bool loadingEarlier;
  final bool loadingLater;

  /// A button that copies what the graph draws, and from what, for
  /// reporting a drawing problem.
  final bool showCopyData;

  @override
  State<JourneyGraphView> createState() => _JourneyGraphViewState();
}

class _JourneyGraphViewState extends State<JourneyGraphView> {
  final ScrollController _scroll = ScrollController();
  final ScrollController _across = ScrollController();

  /// How far the graph is pulled past an edge: negative past the left one.
  final ValueNotifier<double> _pull = ValueNotifier(0);

  /// Whether this drag has already asked for a page.
  bool _pulled = false;

  /// Null until fitted to the height available.
  double? _pxPerMinute;

  /// The zoom it was fitted at, which the columns are spaced for.
  double? _fittedPxPerMinute;
  late GraphScale _scale;

  /// Text widths, measured once per graph.
  final Map<String, double> _textWidths = {};

  /// The last spacing worked out, and what it was worked out for.
  (double, RideBadges, String)? _spacedFor;
  ({List<double> xs, double width}) _columns = (xs: const [], width: 0);

  /// The room it was last laid out in, and whether the copy button has
  /// just been tapped.
  Size _size = Size.zero;
  bool _copied = false;

  final Map<int, Offset> _pointers = {};
  double? _pinchStartSpan;
  double _pinchStartZoom = 1;
  DateTime? _pinchTime;
  double _pinchFocus = 0;

  JourneyGraph get graph => widget.graph;
  int get selected => widget.selected;
  ValueChanged<int> get onSelect => widget.onSelect;
  JourneyLocks get locks => widget.locks;
  ValueChanged<GraphStation>? get onStationTap => widget.onStationTap;
  ValueChanged<GraphRide>? get onRideTap => widget.onRideTap;

  @override
  void didUpdateWidget(JourneyGraphView old) {
    super.didUpdateWidget(old);
    if (old.graph == widget.graph) return;
    _spacedFor = null;
    final before = old.graph.itineraries;
    final kept = before.isEmpty
        ? -1
        : widget.graph.itineraries.indexOf(before.first);
    if (kept < 0 || _pxPerMinute == null) {
      // New results: fit them afresh, from the top.
      _pxPerMinute = null;
      if (_scroll.hasClients) _scroll.jumpTo(0);
      if (_across.hasClients) _across.jumpTo(0);
      return;
    }
    // A page more of the same results: keep the zoom, and keep the moment
    // at the top and the first result shown before where they were.
    final top = _scale.timeAt(
      _scroll.hasClients ? _scroll.offset - _kTopPad : 0,
    );
    final x = _columns.xs.isEmpty ? 0.0 : _columns.xs.first;
    final across = _across.hasClients ? _across.offset : 0.0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_scroll.hasClients) {
        final position = _scroll.position;
        _scroll.jumpTo(
          (_kTopPad + _scale.yOf(top)).clamp(
            position.minScrollExtent,
            position.maxScrollExtent,
          ),
        );
      }
      if (_across.hasClients && kept < _columns.xs.length) {
        final position = _across.position;
        _across.jumpTo(
          (across + _columns.xs[kept] - x).clamp(
            position.minScrollExtent,
            position.maxScrollExtent,
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _across.dispose();
    _pull.dispose();
    super.dispose();
  }

  bool get _pinching => _pinchStartSpan != null;

  void _pointerDown(PointerDownEvent event) {
    _pointers[event.pointer] = event.localPosition;
    if (_pointers.length == 2) _startPinch();
  }

  void _pointerMove(PointerMoveEvent event) {
    if (!_pointers.containsKey(event.pointer)) return;
    _pointers[event.pointer] = event.localPosition;
    if (_pinching) _updatePinch();
  }

  void _pointerUp(PointerEvent event) {
    _pointers.remove(event.pointer);
    if (_pinching && _pointers.length < 2) {
      setState(() => _pinchStartSpan = null);
    }
  }

  void _startPinch() {
    final [a, b] = _pointers.values.toList();
    _pinchFocus = (a.dy + b.dy) / 2;
    setState(() {
      _pinchStartSpan = math.max((a.dy - b.dy).abs(), _kMinPinchSpan);
      _pinchStartZoom = _pxPerMinute!;
      // The moment under the fingers, which has to stay under them.
      _pinchTime = _scale.timeAt(_scroll.offset + _pinchFocus - _kTopPad);
    });
  }

  void _updatePinch() {
    final [a, b] = _pointers.values.toList();
    final span = math.max((a.dy - b.dy).abs(), _kMinPinchSpan);
    final zoom = (_pinchStartZoom * span / _pinchStartSpan!).clamp(
      _kMinZoom,
      _kMaxZoom,
    );
    final scale = GraphScale(graph, zoom, badges: _badges);
    final offset = _kTopPad + scale.yOf(_pinchTime!) - _pinchFocus;
    setState(() => _pxPerMinute = zoom);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final position = _scroll.position;
      _scroll.jumpTo(
        offset.clamp(position.minScrollExtent, position.maxScrollExtent),
      );
    });
  }

  /// What a tap on something [through] those results does: [lock] it when
  /// the selected result is among them, else select the first of them.
  VoidCallback _tap(List<int> through, VoidCallback? lock) {
    if (through.contains(selected)) return lock ?? () {};
    return () => onSelect(through.first);
  }

  Widget _fade(bool onSelected, Widget child) =>
      onSelected ? child : Opacity(opacity: _kUnselectedOpacity, child: child);

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        _size = constraints.biggest;
        _nameRides(context);
        final implicit = _implicitlyLocked;
        final badges = _badges;
        final zoom = _pxPerMinute ??= _fittedPxPerMinute = graph.fitPxPerMinute(
          graph.firstArrival,
          constraints.maxHeight - _kHeaderHeight - _kTopPad - _kBottomPad,
          badges: badges,
        );
        _scale = GraphScale(graph, zoom, badges: badges);
        final columns = _spaceColumns(context, badges);
        final geometry = _Geometry(graph, columns.xs, _scale);
        // Never narrower than the screen: the graph keeps to the left, and
        // the grid runs on to the edge.
        final width = math.max(columns.width, constraints.maxWidth);
        final header = Container(
          width: width,
          height: _kHeaderHeight,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: AppColors.hairline)),
          ),
          child: Stack(
            children: [
              for (var i = 0; i < graph.columnCount; i++)
                _durationLabel(geometry, i),
              for (var i = 1; i < graph.columnCount; i++)
                _headerDivider(geometry, i),
            ],
          ),
        );
        final canvas = SizedBox(
          width: width,
          height: _kTopPad + _scale.height + _kBottomPad,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _GraphPainter(
                    geometry,
                    now: widget.now ?? DateTime.now(),
                    accent: accent,
                    selected: selected,
                  ),
                ),
              ),
              for (final ride in graph.rides)
                _rideBar(
                  geometry,
                  ride,
                  accent,
                  badged: badges.keys.contains(ride.key),
                ),
              ..._stationMarkers(geometry, accent, badges.keys),
              for (final ride in graph.rides)
                if (_lockOf(ride, implicit) case final lock?)
                  _lockBadge(geometry, ride, lock, accent),
              ..._streetTimes(geometry, badges.keys),
              for (final end in [...graph.departures, ...graph.arrivals])
                if (end.hasStreetLeg) _endNode(geometry, end),
              for (final departure in graph.departures)
                _departureLabel(geometry, departure),
              for (final arrival in graph.arrivals)
                _arrivalLabel(geometry, arrival),
            ],
          ),
        );
        final body = SizedBox(
          width: width,
          height: constraints.maxHeight,
          child: Column(
            children: [
              header,
              Expanded(
                child: Listener(
                  onPointerDown: _pointerDown,
                  onPointerMove: _pointerMove,
                  onPointerUp: _pointerUp,
                  onPointerCancel: _pointerUp,
                  child: SingleChildScrollView(
                    controller: _scroll,
                    physics: _pinching
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    child: canvas,
                  ),
                ),
              ),
            ],
          ),
        );
        // Always scrollable across, however few results, so it can be
        // pulled past either edge for more.
        return Stack(
          children: [
            NotificationListener<ScrollNotification>(
              onNotification: _scrolledAcross,
              child: SingleChildScrollView(
                controller: _across,
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                child: body,
              ),
            ),
            _axis(geometry, accent),
            _edgeHint(left: true),
            _edgeHint(left: false),
            if (widget.showCopyData) _copyButton(),
          ],
        );
      },
    );
  }

  /// The time axis, pinned to the left edge so the time stays readable
  /// however far across the graph is scrolled. It follows the graph up and
  /// down, and covers the columns that scroll under it.
  Widget _axis(_Geometry g, Color accent) => Positioned(
    left: 0,
    top: _kHeaderHeight,
    bottom: 0,
    width: _kAxisWidth,
    child: IgnorePointer(
      child: ClipRect(
        child: CustomPaint(
          painter: _AxisPainter(
            g,
            DefaultTextStyle.of(context).style,
            scroll: _scroll,
            now: widget.now ?? DateTime.now(),
            accent: accent,
          ),
        ),
      ),
    ),
  );

  /// Follows a pull past either edge, and asks for a page once per drag
  /// when it goes far enough.
  bool _scrolledAcross(ScrollNotification notification) {
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.horizontal) {
      return false;
    }
    final metrics = notification.metrics;
    final past = metrics.pixels < metrics.minScrollExtent
        ? metrics.pixels - metrics.minScrollExtent
        : metrics.pixels > metrics.maxScrollExtent
        ? metrics.pixels - metrics.maxScrollExtent
        : 0.0;
    // A pull can be reported while the graph is being laid out, when the
    // scroll settles against a changed width; the hint waits for the frame.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pull.value = past;
      });
    } else {
      _pull.value = past;
    }
    if (notification is ScrollStartNotification) _pulled = false;
    final dragging =
        notification is ScrollUpdateNotification &&
        notification.dragDetails != null;
    if (dragging && !_pulled && past.abs() >= _kPullToLoad) {
      final load = past < 0 ? widget.onLoadEarlier : widget.onLoadLater;
      if (load != null) {
        _pulled = true;
        load();
      }
    }
    return false;
  }

  /// What pulling past an edge does, in the gap the pull opens: say so
  /// while pulling, and show the page loading once asked for.
  Widget _edgeHint({required bool left}) {
    final load = left ? widget.onLoadEarlier : widget.onLoadLater;
    final loading = left ? widget.loadingEarlier : widget.loadingLater;
    final muted = AppColors.black.withValues(alpha: 0.6);
    return Positioned(
      left: left ? 0 : null,
      right: left ? null : 0,
      top: 0,
      bottom: 0,
      width: _kPullToLoad,
      child: ValueListenableBuilder<double>(
        valueListenable: _pull,
        builder: (context, pull, _) {
          final shown = loading
              ? 1.0
              : load == null
              ? 0.0
              : ((left ? -pull : pull) / _kPullToLoad).clamp(0.0, 1.0);
          return IgnorePointer(
            child: Opacity(
              opacity: shown,
              child: Center(
                child: loading
                    ? Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.white,
                          shape: BoxShape.circle,
                          boxShadow: const [
                            BoxShadow(color: Color(0x22000000), blurRadius: 6),
                          ],
                        ),
                        child: const CupertinoActivityIndicator(),
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            left
                                ? LucideIcons.chevronsLeft
                                : LucideIcons.chevronsRight,
                            size: 18,
                            color: muted,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            left ? 'Earlier' : 'Later',
                            style: TextFormats.tiny.copyWith(color: muted),
                          ),
                        ],
                      ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _copyButton() {
    final muted = AppColors.black.withValues(alpha: 0.6);
    return Positioned(
      right: 12,
      bottom: 12,
      child: GestureDetector(
        onTap: _copyData,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(14),
            boxShadow: const [
              BoxShadow(color: Color(0x22000000), blurRadius: 6),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _copied ? LucideIcons.check : LucideIcons.copy,
                size: 14,
                color: muted,
              ),
              const SizedBox(width: 6),
              Text(
                _copied ? 'Copied' : 'Copy canvas data',
                style: TextFormats.caption.copyWith(color: muted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _copyData() async {
    await Clipboard.setData(ClipboardData(text: jsonEncode(canvasData)));
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _copied = false);
  }

  /// What the graph draws and from what, as JSON: the results as the
  /// planner sent them, less what only the map needs, the zoom and room it
  /// was laid out at, and where each ride went. Enough to draw it again.
  @visibleForTesting
  Map<String, dynamic> get canvasData {
    final g = _Geometry(graph, _columns.xs, _scale);
    return {
      'view': {
        'width': _size.width,
        'height': _size.height,
        'devicePixelRatio': MediaQuery.maybeDevicePixelRatioOf(context),
        'textScale': MediaQuery.maybeTextScalerOf(context)?.scale(1),
      },
      'pxPerMinute': _pxPerMinute,
      'fittedPxPerMinute': _fittedPxPerMinute,
      'scroll': {
        'across': _across.hasClients ? _across.offset : 0,
        'down': _scroll.hasClients ? _scroll.offset : 0,
      },
      'selected': selected,
      'locks': {
        'rides': locks.rideKeys.toList(),
        'stations': locks.stationKeys.toList(),
      },
      'columns': _columns.xs,
      'rides': [
        for (final ride in graph.rides)
          {
            'key': ride.key,
            'name': ride.leg.displayName,
            'itineraries': ride.itineraries,
            'x': g.x(ride),
            'top': g.y(ride.start),
            'bottom': g.y(ride.end),
          },
      ],
      'itineraries': [
        for (final itinerary in graph.itineraries)
          _withoutShapes(itinerary.sourceJson),
      ],
    };
  }

  /// [json] without each leg's shape, steps and stops along the way: most
  /// of its size, and nothing the graph draws.
  static Map<String, dynamic>? _withoutShapes(Map<String, dynamic>? json) {
    if (json == null) return null;
    return {
      ...json,
      'legs': [
        for (final leg in json['legs'] as List? ?? const [])
          {
            for (final MapEntry(:key, :value) in (leg as Map).entries)
              if (key != 'legGeometry' &&
                  key != 'steps' &&
                  key != 'intermediateStops')
                key: value,
          },
      ],
    };
  }

  double _textWidth(BuildContext context, String text, TextStyle style) =>
      _textWidths.putIfAbsent(
        '${style.fontSize}|$text',
        () => (TextPainter(
          text: TextSpan(
            text: text,
            style: DefaultTextStyle.of(context).style.merge(style),
          ),
          textDirection: TextDirection.ltr,
        )..layout()).width,
      );

  double _stationWidth(BuildContext context, GraphStation station) =>
      _textWidth(
        context,
        stationLabel(station.name),
        _StationMarker.textStyle(AppColors.black),
      ) +
      _StationMarker.chrome(locked: locks.stationKeys.contains(station.key));

  /// Column centres, from the axis: each column only as far from the last
  /// as what sits beside it at the same time needs.
  ///
  /// Worked out at the zoom the graph opened at, and kept while zooming in,
  /// where things only move further apart; zooming out past it, where they
  /// can come side by side, spaces them again.
  ({List<double> xs, double width}) _spaceColumns(
    BuildContext context,
    RideBadges badges,
  ) {
    final zoom = math.min(_pxPerMinute!, _fittedPxPerMinute ?? _pxPerMinute!);
    // Locked stations, whose names grow a lock.
    final key = (
      zoom,
      badges,
      '${(locks.stationKeys.toList()..sort()).join('|')}'
          '#${widget.planLetters.keys.join(',')}',
    );
    if (_spacedFor == key) return _columns;
    final scale = zoom == _pxPerMinute
        ? _scale
        : GraphScale(graph, zoom, badges: badges);
    double y(DateTime time) => scale.yOf(time);

    final boxes = <GraphBox>[];
    for (final ride in graph.rides) {
      final top = y(ride.start), bottom = y(ride.end);
      boxes.add(
        GraphBox(
          ride,
          left: _kBarWidth / 2,
          right: _kBarWidth / 2,
          top: top,
          bottom: bottom,
        ),
      );
      if (badges.keys.contains(ride.key)) {
        const inside = _LockBadge.size - _LockBadge.overhang;
        boxes.add(
          GraphBox(
            ride,
            left: inside - _kBarWidth / 2,
            right: _kBarWidth / 2 + _LockBadge.overhang,
            top: bottom - inside,
            bottom: bottom + _LockBadge.overhang,
          ),
        );
      }
    }
    void label(
      GraphStation station,
      GraphRide ride,
      DateTime time, {
      required bool above,
      GraphEnd? beside,
    }) {
      final half = _stationWidth(context, station) / 2;
      final at = above
          ? y(time) - _StationMarker.labelHeight - 1
          : y(time) +
                1 +
                (beside == null && badges.keys.contains(ride.key)
                    ? _LockBadge.overhang
                    : 0);
      boxes.add(
        GraphBox(
          beside ?? ride,
          left: half,
          right: half,
          top: at,
          bottom: at + _StationMarker.labelHeight,
        ),
      );
    }

    for (final change in graph.changes) {
      if (!_namedAtBoarding(change)) {
        label(change.alighting, change.from, change.off.endTime, above: false);
      }
      if (change.changesStation) {
        label(change.boarding, change.to, change.on.startTime, above: true);
      }
    }
    for (final end in [...graph.departures, ...graph.arrivals]) {
      label(
        end.station,
        end.ride,
        end.rideTime,
        above: end is GraphDeparture,
        beside: end.besideRide ? end : null,
      );
    }
    for (final arrival in graph.arrivals) {
      final at = y(arrival.time) + 2 + _arrivalDrop(arrival, badges.keys);
      boxes.add(
        GraphBox(
          arrival,
          left: _kArrivalWidth / 2,
          right: _kArrivalWidth / 2,
          top: at,
          bottom: at + _kArrivalHeight,
        ),
      );
    }
    for (final departure in graph.departures) {
      final at = y(departure.time) - 2 - _departureLift(departure);
      boxes.add(
        GraphBox(
          departure,
          left: _kArrivalWidth / 2,
          right: _kArrivalWidth / 2,
          top: at - _kDepartureHeight,
          bottom:
              y(departure.time) +
              (departure.hasStreetLeg ? _kStartNodeSize / 2 : 0),
        ),
      );
    }
    // The time a street leg takes, beside it halfway: right of the end,
    // and as far again as the ride may lie to that side.
    for (final end in [...graph.departures, ...graph.arrivals]) {
      final text = _streetTimeText(end);
      if (text == null) continue;
      final mid = _streetTimeY(end, y, badges.keys);
      boxes.add(
        GraphBox(
          end,
          left: 0,
          right:
              _kBarWidth / 2 +
              _kStreetTimeGap +
              _textWidth(context, text, _streetTimeStyle),
          top: mid - _kStreetTimeHeight / 2,
          bottom: mid + _kStreetTimeHeight / 2,
        ),
      );
    }

    final durations = [
      for (var i = 0; i < graph.columnCount; i++)
        _textWidth(
              context,
              formatDuration(graph.itineraries[i].duration),
              _durationStyle,
            ) +
            (widget.planLetters.containsKey(i) ? _kPlanTagRoom : 0),
    ];
    final xs = packColumns(
      graph.columnCount,
      boxes,
      minGaps: [
        0,
        for (var i = 1; i < graph.columnCount; i++)
          (durations[i - 1] + durations[i]) / 2 + _kHeaderGap,
      ],
      margin: _kSideMargin,
    );

    // Shifted so whatever reaches furthest left clears the axis.
    double centreOf(GraphSpan span) =>
        (xs[span.firstColumn] + xs[span.lastColumn]) / 2;
    var leftmost = 0.0, rightmost = 0.0;
    for (var i = 0; i < xs.length; i++) {
      leftmost = math.min(leftmost, xs[i] - durations[i] / 2);
      rightmost = math.max(rightmost, xs[i] + durations[i] / 2);
    }
    for (final box in boxes) {
      leftmost = math.min(leftmost, centreOf(box.span) - box.left);
      rightmost = math.max(rightmost, centreOf(box.span) + box.right);
    }
    final shift = _kAxisWidth + 4 - leftmost;
    _spacedFor = key;
    return _columns = (
      xs: [for (final x in xs) x + shift],
      width: rightmost + shift + _kRightPad,
    );
  }

  /// Rides fixed along with a locked one on the same results: a backup
  /// keeps the journey up to the locked ride, so everything before it;
  /// catching a ride keeps everything after it.
  Set<String> get _implicitlyLocked {
    final implicit = <String>{};
    for (final locked in graph.rides) {
      if (!_isLocked(locked)) continue;
      for (final ride in graph.rides) {
        // The side the lock keeps: after the ride when catching it, else
        // up to it.
        final otherSide = locks.keepsAfter
            ? ride.start.isBefore(locked.end)
            : ride.end.isAfter(locked.start);
        if (ride == locked || _isLocked(ride) || otherSide) {
          continue;
        }
        if (locked.itineraries.every(ride.itineraries.contains)) {
          implicit.add(ride.key);
        }
      }
    }
    return implicit;
  }

  Widget _durationLabel(_Geometry g, int column) {
    // As wide as the room either side, for something to tap.
    final xs = g.columns;
    final room = [
      if (column > 0) xs[column] - xs[column - 1],
      if (column < xs.length - 1) xs[column + 1] - xs[column],
    ].fold(double.infinity, math.min);
    final width = room.isFinite ? room : 80.0;
    return Positioned(
      left: xs[column] - width / 2,
      top: 4,
      width: width,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onSelect(column),
        // The plan's mark stays at full strength on a faded column: a pale
        // outline on white is lost, and it is how a plan is found.
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (widget.planLetters[column] case final letter?) ...[
              if (letter.isEmpty)
                Icon(
                  LucideIcons.bookmarkCheck,
                  size: 14,
                  color: AppColors.accentOf(context),
                )
              else
                PlanLetterTag(letter: letter, size: 14),
              const SizedBox(width: 3),
            ],
            Flexible(
              child: _fade(
                column == selected,
                Text(
                  formatDuration(graph.itineraries[column].duration),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.visible,
                  style: _durationStyle,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A hairline between [column]'s duration and the one before it.
  Widget _headerDivider(_Geometry g, int column) {
    final xs = g.columns;
    return Positioned(
      left: (xs[column - 1] + xs[column]) / 2,
      top: 5,
      bottom: 5,
      width: 1,
      child: ColoredBox(color: AppColors.hairline),
    );
  }

  /// Whether a ride drawn as [ride]'s bar is locked: any one result's.
  bool _isLocked(GraphRide ride) => ride.keys.any(locks.rideKeys.contains);

  _Lock? _lockOf(GraphRide ride, Set<String> implicit) => _isLocked(ride)
      ? _Lock.explicit
      : implicit.contains(ride.key)
      ? _Lock.implicit
      : null;

  /// Every locked ride carries a badge on its bottom corner, which the
  /// scale makes room for.
  RideBadges get _badges => RideBadges(
    keys: {
      for (final ride in graph.rides)
        if (_isLocked(ride)) ride.key,
      ..._implicitlyLocked,
    },
    rideHeight: _kLockedRideHeight,
    overhang: _LockBadge.overhang,
    heights: _nameHeights,
  );

  /// What each ride's bar says, in lines that fit, by [GraphRide.key].
  final Map<String, _Name> _names = {};
  JourneyGraph? _namedGraph;
  Map<String, double> _nameHeights = const {};

  /// Fills [_names] and [_nameHeights] for the graph, once.
  void _nameRides(BuildContext context) {
    if (identical(_namedGraph, graph)) return;
    _namedGraph = graph;
    _names.clear();
    final base = DefaultTextStyle.of(context).style;
    final scaler = MediaQuery.textScalerOf(context);
    final room = _kBarWidth - 2 * _RideBar.textSide;
    bool Function(String) fits(TextStyle style) =>
        (line) =>
            (TextPainter(
              text: TextSpan(text: line, style: base.merge(style)),
              textDirection: TextDirection.ltr,
              textScaler: scaler,
              maxLines: 1,
            )..layout()).width <=
            room;
    final fitsName = fits(_RideBar.nameStyle(AppColors.solidWhite));
    final fitsNote = fits(_RideBar.noteStyle(AppColors.solidWhite));
    final fitsTime = fits(_RideBar.timeStyle(AppColors.solidWhite));
    final heights = <String, double>{};
    for (final ride in graph.rides) {
      final (name, note) = _RideBar.fullName(ride.leg);
      final lines = _names[ride.key] ??= (
        main: breakLines(name, fitsName),
        note: note == null ? const <String>[] : breakLines(note, fitsNote),
        time: breakLines(
          formatDuration(ride.end.difference(ride.start).inSeconds),
          fitsTime,
        ),
      );
      heights[ride.key] = _RideBar.heightFor(lines, scaler);
    }
    _nameHeights = heights;
  }

  /// A circle on the bar's bottom right corner, mostly over the bar. The
  /// scale leaves room for it: the bar is tall enough to keep it clear of
  /// the name, and the station name below moves down past it.
  Widget _lockBadge(_Geometry g, GraphRide ride, _Lock lock, Color accent) {
    return Positioned(
      left: g.x(ride) + _kBarWidth / 2 - _LockBadge.inside,
      top: g.y(ride.end) - _LockBadge.inside,
      child: IgnorePointer(
        child: _LockBadge(
          color: legSpineColor(
            leg: ride.leg,
            background: AppColors.white,
            accent: accent,
          ),
          implicit: lock == _Lock.implicit,
        ),
      ),
    );
  }

  Widget _rideBar(
    _Geometry g,
    GraphRide ride,
    Color accent, {
    required bool badged,
  }) {
    final top = g.y(ride.start);
    final height = g.y(ride.end) - top;
    final color = legSpineColor(
      leg: ride.leg,
      background: AppColors.white,
      accent: accent,
    );
    return Positioned(
      left: g.x(ride) - _kBarWidth / 2,
      top: top,
      width: _kBarWidth,
      height: height,
      child: GestureDetector(
        onTap: _tap(
          ride.itineraries,
          onRideTap == null ? null : () => onRideTap!(ride),
        ),
        child: _fade(
          ride.itineraries.contains(selected),
          Stack(
            children: [
              _RideBar(
                ride: ride,
                name: _names[ride.key]!,
                color: color,
                height: height,
                badged: badged,
              ),
              ..._unridden(g, ride, top, height),
            ],
          ),
        ),
      ),
    );
  }

  /// Where the selected result is not on [ride]'s train, though others
  /// are: before it gets on and after it gets off, veiled as a ride of
  /// another result is.
  List<Widget> _unridden(
    _Geometry g,
    GraphRide ride,
    double top,
    double height,
  ) {
    if (!ride.itineraries.contains(selected)) return const [];
    final own = ride.legOf(selected);
    final on = g.y(own.startTime) - top, off = g.y(own.endTime) - top;
    final veil = AppColors.white.withValues(alpha: 1 - _kUnselectedOpacity);
    Widget veiled(double from, double to, {required bool atTop}) => Positioned(
      left: 0,
      right: 0,
      top: from,
      height: to - from,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: veil,
          borderRadius: atTop
              ? const BorderRadius.vertical(top: Radius.circular(_kBarRadius))
              : const BorderRadius.vertical(
                  bottom: Radius.circular(_kBarRadius),
                ),
        ),
      ),
    );
    return [
      if (on > 0) veiled(0, on, atTop: true),
      if (off < height) veiled(off, height, atTop: false),
    ];
  }

  /// Where each station is named: where each change gets off, and where
  /// it gets on when that is a different station, and where the results
  /// get on first and off last. Once per station, ride and time.
  List<_StationName> _stationNames(_Geometry g, Set<String> badged) {
    final seen = <String>{};
    final names = <_StationName>[];
    void add(
      GraphStation station,
      GraphRide ride,
      DateTime at, {
      required bool above,
      GraphEnd? beside,
    }) {
      final span = beside ?? ride;
      if (!seen.add(
        '${station.key}@${span.slot}@${at.millisecondsSinceEpoch}',
      )) {
        return;
      }
      final overhang = !above && beside == null && badged.contains(ride.key);
      names.add((
        station: station,
        itineraries: beside?.itineraries ?? ride.itineraries,
        center: Offset(
          g.x(span),
          g.y(at) + (overhang ? _LockBadge.overhang : 0),
        ),
        width: _stationWidth(context, station),
        above: above,
      ));
    }

    for (final change in graph.changes) {
      if (!_namedAtBoarding(change)) {
        add(change.alighting, change.from, change.off.endTime, above: false);
      }
      if (change.changesStation) {
        add(change.boarding, change.to, change.on.startTime, above: true);
      }
    }
    for (final end in [...graph.departures, ...graph.arrivals]) {
      add(
        end.station,
        end.ride,
        end.rideTime,
        above: end is GraphDeparture,
        beside: end.besideRide ? end : null,
      );
    }
    return names;
  }

  List<Widget> _stationMarkers(_Geometry g, Color accent, Set<String> badged) =>
      [
        for (final name in _stationNames(g, badged))
          _StationMarker.positioned(
            station: name.station,
            center: name.center,
            width: name.width,
            above: name.above,
            locked: locks.stationKeys.contains(name.station.key),
            accent: accent,
            onSelected: name.itineraries.contains(selected),
            onTap: _tap(
              name.itineraries,
              onStationTap == null ? null : () => onStationTap!(name.station),
            ),
          ),
      ];

  /// Whether [change] stays at a station already named where it gets on,
  /// because some result sets off on that ride there: the name under the
  /// ride it changes from would say the same again.
  bool _namedAtBoarding(GraphChange change) =>
      !change.changesStation &&
      graph.departures.any(
        (departure) =>
            departure.ride == change.to &&
            !departure.besideRide &&
            departure.rideTime == change.on.startTime,
      );

  /// How far the departure time sits above the time it marks: clear of the
  /// start node, or of the station name over the first ride.
  static double _departureLift(GraphDeparture departure) =>
      departure.hasStreetLeg
      ? _kStartNodeSize / 2
      : _StationMarker.labelHeight + 1;

  /// How far the arrival time sits below the time it marks: clear of the
  /// station name under the last ride, and its lock badge, when the result
  /// arrives as the ride gets in.
  static double _arrivalDrop(GraphArrival arrival, Set<String> badged) =>
      arrival.hasStreetLeg
      ? _kStartNodeSize / 2
      : _StationMarker.labelHeight +
            1 +
            (!arrival.besideRide && badged.contains(arrival.ride.key)
                ? _LockBadge.overhang
                : 0);

  /// When the results leave, over where they set off: on the axis's level
  /// for that time.
  Widget _departureLabel(_Geometry g, GraphDeparture departure) {
    return Positioned(
      left: g.x(departure) - _kArrivalWidth / 2,
      top:
          g.y(departure.time) -
          2 -
          _departureLift(departure) -
          _kDepartureHeight,
      width: _kArrivalWidth,
      height: _kDepartureHeight,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _tap(departure.itineraries, null),
        child: _fade(
          departure.itineraries.contains(selected),
          Text(
            formatTime(departure.time),
            textAlign: TextAlign.center,
            style: TextFormats.caption.copyWith(color: AppColors.black),
          ),
        ),
      ),
    );
  }

  /// Where a result sets off on its way to the first ride, or gets in on
  /// its way from the last: a circle with what that way is made by.
  Widget _endNode(_Geometry g, GraphEnd end) {
    final color = kStreetLegColor;
    return Positioned(
      left: g.x(end) - _kStartNodeSize / 2,
      top: g.y(end.time) - _kStartNodeSize / 2,
      width: _kStartNodeSize,
      height: _kStartNodeSize,
      child: GestureDetector(
        onTap: _tap(end.itineraries, null),
        child: _fade(
          end.itineraries.contains(selected),
          Container(
            decoration: BoxDecoration(
              color: AppColors.white,
              shape: BoxShape.circle,
              border: Border.all(color: color, width: 2),
            ),
            child: Icon(getLegIcon(end.streetMode), size: 12, color: color),
          ),
        ),
      ),
    );
  }

  /// Where the time a street leg takes is written: halfway between the
  /// node at [end] and the station name at the ride.
  static double _streetTimeY(
    GraphEnd end,
    double Function(DateTime) y,
    Set<String> badged,
  ) {
    const node = _kStartNodeSize / 2;
    const name = _StationMarker.labelHeight + 1;
    if (end is GraphDeparture) {
      return (y(end.time) + node + y(end.rideTime) - name) / 2;
    }
    // Under a locked ride, the name hangs below its badge.
    final badge = badged.contains(end.ride.key) ? _LockBadge.overhang : 0.0;
    return (y(end.rideTime) + badge + name + y(end.time) - node) / 2;
  }

  /// How long the street leg at [end] takes, in whole minutes; null with
  /// no street leg, or one too short to say.
  static String? _streetTimeText(GraphEnd end) {
    if (!end.hasStreetLeg) return null;
    final seconds = end.streetTime.inSeconds;
    if (seconds < 60) return null;
    return formatDuration(seconds);
  }

  /// The time each street leg takes, where it fits: a walk too short to
  /// leave room between the station name and its node, or one written over
  /// another label, goes without. The node's tap still says it.
  ///
  /// Within a column, the labels that name things are placed first and
  /// the walk times only fill the room they leave; across columns,
  /// [_spaceColumns] already keeps everything apart.
  List<Widget> _streetTimes(_Geometry g, Set<String> badged) {
    final taken = _namingLabels(g, badged);
    final shown = <Widget>[];
    for (final end in [...graph.departures, ...graph.arrivals]) {
      final text = _streetTimeText(end);
      if (text == null) continue;
      final box = Rect.fromLTWH(
        (g.x(end) + g.x(end.ride)) / 2 + _kStreetTimeGap,
        _streetTimeY(end, g.y, badged) - _kStreetTimeHeight / 2,
        _textWidth(context, text, _streetTimeStyle),
        _kStreetTimeHeight,
      );
      if (taken.any(box.overlaps)) continue;
      taken.add(box);
      shown.add(_streetTime(end, text, box));
    }
    return shown;
  }

  /// Where the labels naming things sit: station names, the times results
  /// leave and get in, end nodes and lock badges.
  List<Rect> _namingLabels(_Geometry g, Set<String> badged) => [
    for (final name in _stationNames(g, badged))
      _StationMarker.boxOf(
        center: name.center,
        width: name.width,
        above: name.above,
      ),
    for (final departure in graph.departures)
      Rect.fromLTWH(
        g.x(departure) - _kArrivalWidth / 2,
        g.y(departure.time) - 2 - _departureLift(departure) - _kDepartureHeight,
        _kArrivalWidth,
        _kDepartureHeight,
      ),
    for (final arrival in graph.arrivals)
      Rect.fromLTWH(
        g.x(arrival) - _kArrivalWidth / 2,
        g.y(arrival.time) + 2 + _arrivalDrop(arrival, badged),
        _kArrivalWidth,
        _kArrivalHeight,
      ),
    for (final end in [...graph.departures, ...graph.arrivals])
      if (end.hasStreetLeg)
        Rect.fromCenter(
          center: Offset(g.x(end), g.y(end.time)),
          width: _kStartNodeSize,
          height: _kStartNodeSize,
        ),
    for (final ride in graph.rides)
      if (badged.contains(ride.key))
        Rect.fromLTWH(
          g.x(ride) + _kBarWidth / 2 - _LockBadge.inside,
          g.y(ride.end) - _LockBadge.inside,
          _LockBadge.size,
          _LockBadge.size,
        ),
  ];

  /// The time the street leg at [end] takes, [text], in [box]: beside it
  /// halfway along.
  Widget _streetTime(GraphEnd end, String text, Rect box) {
    return Positioned(
      left: box.left,
      top: box.top,
      child: IgnorePointer(
        child: _fade(
          end.itineraries.contains(selected),
          Text(text, style: _streetTimeStyle),
        ),
      ),
    );
  }

  Widget _arrivalLabel(_Geometry g, GraphArrival arrival) {
    return Positioned(
      left: g.x(arrival) - _kArrivalWidth / 2,
      top: g.y(arrival.time) + 2 + _arrivalDrop(arrival, _badges.keys),
      width: _kArrivalWidth,
      child: _fade(
        arrival.itineraries.contains(selected),
        Column(
          children: [
            // Where the result ends in a node, the node marks the place.
            if (!arrival.hasStreetLeg)
              Icon(LucideIcons.chevronDown, size: 14, color: AppColors.black),
            Text(
              formatTime(arrival.time),
              style: TextFormats.caption.copyWith(color: AppColors.black),
            ),
          ],
        ),
      ),
    );
  }
}

/// A station's name on the graph: under the end of a ride or over its
/// start, centred on [center], for the results in [itineraries].
typedef _StationName = ({
  GraphStation station,
  List<int> itineraries,
  Offset center,
  double width,
  bool above,
});

/// Where things go: columns across, time down at the current zoom.
class _Geometry {
  const _Geometry(this.graph, this.columns, this.scale);

  final JourneyGraph graph;

  /// The centre of each result's column.
  final List<double> columns;
  final GraphScale scale;

  /// The centre of [span]: a ride's bar across every result that takes it,
  /// an end across the results that end there.
  double x(GraphSpan span) =>
      (columns[span.firstColumn] + columns[span.lastColumn]) / 2;
  double y(DateTime time) => _kTopPad + scale.yOf(time);
}

class _RideBar extends StatelessWidget {
  const _RideBar({
    required this.ride,
    required this.name,
    required this.color,
    required this.height,
    this.badged = false,
  });

  final GraphRide ride;

  /// Whether a lock badge sits on its bottom corner, which the time must
  /// stay clear of.
  final bool badged;

  /// Its name, broken into lines that fit.
  final _Name name;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    // From the feed's colours rather than [color], which is moved to stand
    // out against the background: the text is the one on the ride's badge.
    final onColor = onLineColorOrAccent(
      ride.leg.routeColor,
      ride.leg.routeTextColor,
    );
    final scaler = MediaQuery.textScalerOf(context);
    final timed =
        height >=
        heightFor(name, scaler) +
            name.time.length * scaler.scale(TextFormats.tiny.fontSize!) * 1.15 +
            (badged ? _LockBadge.inside : 0);
    return Container(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(_kBarRadius),
      ),
      padding: const EdgeInsets.fromLTRB(textSide, _textTop, textSide, 0),
      alignment: Alignment.topCenter,
      clipBehavior: Clip.hardEdge,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final line in name.main)
            Text(
              line,
              maxLines: 1,
              softWrap: false,
              textAlign: TextAlign.center,
              style: nameStyle(onColor),
            ),
          for (final line in name.note)
            Text(
              line,
              maxLines: 1,
              softWrap: false,
              textAlign: TextAlign.center,
              style: noteStyle(onColor),
            ),
          // How long the ride takes, when the bar has room for it.
          if (timed)
            for (final line in name.time)
              Text(
                line,
                maxLines: 1,
                softWrap: false,
                textAlign: TextAlign.center,
                style: timeStyle(onColor),
              ),
        ],
      ),
    );
  }

  static const double _textTop = 3;

  /// Kept clear either side of the text, so it does not run into the edge.
  static const double textSide = 2;

  static TextStyle nameStyle(Color color) =>
      TextFormats.captionMedium.copyWith(color: color, height: 1.15);

  /// What the name carries in brackets, often the train's number: under
  /// it, smaller and in a lighter weight.
  static TextStyle noteStyle(Color color) =>
      TextFormats.tiny.copyWith(color: color, height: 1.15);

  static TextStyle timeStyle(Color color) =>
      TextFormats.tiny.copyWith(color: color, height: 1.15);

  /// How tall a bar has to be to hold [name], not counting its time.
  static double heightFor(_Name name, TextScaler scaler) =>
      _textTop +
      name.main.length *
          scaler.scale(TextFormats.captionMedium.fontSize!) *
          1.15 +
      name.note.length * scaler.scale(TextFormats.tiny.fontSize!) * 1.15 +
      _textTop;

  /// The name the rest of the app shows for [leg], whole: what is in
  /// brackets apart, without them. "RB15 (84284)" → RB15 and 84284.
  static (String, String?) fullName(Leg leg) {
    final raw = (leg.displayName ?? leg.routeShortName ?? '').trim();
    final brackets = RegExp(r'\(([^)]*)\)');
    final notes = [
      for (final match in brackets.allMatches(raw))
        if (match[1]!.trim().isNotEmpty) match[1]!.trim(),
    ];
    final name = raw.replaceAll(brackets, ' ').replaceAll(RegExp(r'\s+'), ' ');
    return (name.trim(), notes.isEmpty ? null : notes.join(' '));
  }
}

/// What a ride's bar says, each in lines that fit: its name, what the name
/// had in brackets, and how long the ride takes.
typedef _Name = ({List<String> main, List<String> note, List<String> time});

class _StationMarker extends StatelessWidget {
  const _StationMarker({
    required this.station,
    required this.locked,
    required this.accent,
    required this.onSelected,
    this.onTap,
  });

  final GraphStation station;
  final bool locked;
  final bool onSelected;
  final Color accent;
  final VoidCallback? onTap;

  static const double labelHeight = 15;

  /// Width a label takes beyond its text: padding, and the lock icon a
  /// locked station shows.
  static double chrome({required bool locked}) => 6 + (locked ? 11 : 0);

  static TextStyle textStyle(Color color) =>
      TextFormats.tiny.copyWith(color: color);

  /// The box [positioned] puts a label in.
  static Rect boxOf({
    required Offset center,
    required double width,
    required bool above,
  }) => Rect.fromLTWH(
    center.dx - width / 2,
    above ? center.dy - labelHeight - 1 : center.dy + 1,
    width,
    labelHeight,
  );

  /// Positioned so the label hangs below [center], the end of a ride, or
  /// sits above it, the start of a ride walked to.
  static Widget positioned({
    required GraphStation station,
    required Offset center,
    required double width,
    required bool above,
    required bool locked,
    required Color accent,
    required bool onSelected,
    VoidCallback? onTap,
  }) {
    final box = boxOf(center: center, width: width, above: above);
    return Positioned(
      left: box.left,
      top: box.top,
      width: width,
      child: _StationMarker(
        station: station,
        locked: locked,
        accent: accent,
        onSelected: onSelected,
        onTap: onTap,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ink = locked ? accent : AppColors.black;
    final label = Container(
      height: labelHeight,
      padding: const EdgeInsets.symmetric(horizontal: 3),
      decoration: BoxDecoration(
        color: AppColors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (locked) ...[
            Icon(LucideIcons.lock, size: 9, color: ink),
            const SizedBox(width: 2),
          ],
          Flexible(
            child: Text(
              stationLabel(station.name),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.visible,
              style: textStyle(ink),
            ),
          ),
        ],
      ),
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Center(
        child: onSelected
            ? label
            : Opacity(opacity: _kUnselectedOpacity, child: label),
      ),
    );
  }
}

/// A ride locked by a tap, or fixed because a later one on the same
/// results was.
enum _Lock { explicit, implicit }

/// How much a lock that follows from another fades.
const double _kImplicitLockOpacity = 0.4;

/// A locked bar is at least this tall, so the badge on its bottom corner
/// stays clear of the name at its top.
const double _kLockedRideHeight = 32;

/// A circle on the bottom right corner of a locked bar, outlined in the
/// bar's colour with the lock in the same line. A lock that follows from a
/// later one is the same badge, fainter.
class _LockBadge extends StatelessWidget {
  const _LockBadge({required this.color, this.implicit = false});

  /// The colour of the bar it sits on.
  final Color color;
  final bool implicit;

  static const double size = 20;

  /// How far it reaches past the corner, right and down: as the first
  /// badges did, a little under half of it.
  static const double overhang = 9;

  /// How much of it lies over the bar, from the corner.
  static const double inside = size - overhang;

  /// The border, and the lock drawn in it with the same line.
  static const double _stroke = 1.5;

  @override
  Widget build(BuildContext context) {
    // Faded towards white rather than made see-through, so the bar does
    // not show through where the badge overlaps it.
    final ink = implicit
        ? Color.lerp(color, AppColors.solidWhite, 1 - _kImplicitLockOpacity)!
        : color;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.white,
        shape: BoxShape.circle,
        border: Border.all(color: ink, width: _stroke),
      ),
      alignment: Alignment.center,
      child: CustomPaint(
        size: const Size.square(12),
        painter: _LockGlyph(ink, _stroke),
      ),
    );
  }
}

/// Lucide's lock, drawn rather than set from the icon font, so its line
/// can match the tab's border at any size.
class _LockGlyph extends CustomPainter {
  const _LockGlyph(this.color, this.stroke);

  final Color color;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    // Lucide draws on a 24 unit grid with the line inside it.
    final unit = size.width / 24;
    canvas.scale(unit);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke / unit
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawRRect(
      RRect.fromLTRBR(3, 11, 21, 22, const Radius.circular(2)),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(7, 11)
        ..lineTo(7, 7)
        ..arcToPoint(const Offset(17, 7), radius: const Radius.circular(5))
        ..lineTo(17, 11),
      paint,
    );
  }

  @override
  bool shouldRepaint(_LockGlyph old) =>
      old.color != color || old.stroke != stroke;
}

/// [shortStationName], cut to [_kMaxStationChars] with an ellipsis.
String stationLabel(String name) {
  final short = shortStationName(name);
  if (short.length <= _kMaxStationChars) return short;
  return '${short.substring(0, _kMaxStationChars - 1).trimRight()}…';
}

class _GraphPainter extends CustomPainter {
  _GraphPainter(
    this.g, {
    required this.now,
    required this.accent,
    required this.selected,
  });

  final _Geometry g;

  final DateTime now;
  final Color accent;
  final int selected;

  @override
  void paint(Canvas canvas, Size size) {
    _paintHours(canvas, size);
    _paintNow(canvas, size);
    for (final change in g.graph.changes) {
      final onSelected =
          change.from.itineraries.contains(selected) &&
          change.to.itineraries.contains(selected);
      final paint = Paint()
        ..color = onSelected
            ? _kChangeColor
            : _kChangeColor.withValues(alpha: _kUnselectedOpacity)
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      final from = Offset(g.x(change.from), g.y(change.off.endTime));
      final to = Offset(g.x(change.to), g.y(change.on.startTime));
      final bend = (to.dy - from.dy) / 2;
      final path = Path()
        ..moveTo(from.dx, from.dy)
        ..cubicTo(from.dx, from.dy + bend, to.dx, to.dy - bend, to.dx, to.dy);
      canvas.drawPath(change.changesStation ? _dashed(path) : path, paint);
    }
    for (final end in [...g.graph.departures, ...g.graph.arrivals]) {
      _paintStreetLeg(canvas, end);
    }
  }

  /// The way to the first ride or from the last, as a dashed spline from
  /// the ride to the time the result leaves or arrives.
  void _paintStreetLeg(Canvas canvas, GraphEnd end) {
    if (end.besideRide) return _paintBeside(canvas, end);
    if (!end.hasStreetLeg) return;
    final at = Offset(g.x(end), g.y(end.time));
    final ride = Offset(g.x(end.ride), g.y(end.rideTime));
    final bend = (ride.dy - at.dy) / 2;
    final path = Path()
      ..moveTo(at.dx, at.dy)
      ..cubicTo(at.dx, at.dy + bend, ride.dx, ride.dy - bend, ride.dx, ride.dy);
    final onSelected = end.itineraries.contains(selected);
    canvas.drawPath(
      _dashed(path, dash: 6, gap: 4),
      Paint()
        ..color = onSelected
            ? kStreetLegColor
            : kStreetLegColor.withValues(alpha: _kUnselectedOpacity)
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );
  }

  /// Where results get on or off a shared train partway along, with no
  /// walk: a rule from their station's name across to the bar, as a
  /// change is drawn.
  void _paintBeside(Canvas canvas, GraphEnd end) {
    final y = g.y(end.rideTime);
    canvas.drawLine(
      Offset(g.x(end), y),
      Offset(g.x(end.ride), y),
      Paint()
        ..color = end.itineraries.contains(selected)
            ? _kChangeColor
            : _kChangeColor.withValues(alpha: _kUnselectedOpacity)
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
  }

  /// An accent rule at the current time, once the first result has left
  /// and until the last has arrived; its dot is on the axis.
  void _paintNow(Canvas canvas, Size size) {
    if (!_isUnderway(g, now)) return;
    final y = g.y(now);
    final paint = Paint()
      ..color = accent
      ..strokeWidth = 1.5;
    canvas.drawLine(Offset(_kAxisWidth - 2, y), Offset(size.width, y), paint);
  }

  /// Grid lines at the finest step that leaves room for their labels.
  void _paintHours(Canvas canvas, Size size) {
    final line = Paint()
      ..color = AppColors.hairline
      ..strokeWidth = 1;
    for (final tick in _ticks(g)) {
      final y = g.y(tick);
      canvas.drawLine(Offset(_kAxisWidth - 4, y), Offset(size.width, y), line);
    }
  }

  static Path _dashed(Path source, {double dash = 4, double gap = 4}) {
    final out = Path();
    for (final PathMetric metric in source.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += dash + gap) {
        out.addPath(metric.extractPath(d, d + dash), Offset.zero);
      }
    }
    return out;
  }

  @override
  bool shouldRepaint(_GraphPainter old) =>
      old.g.graph != g.graph ||
      old.g.scale != g.scale ||
      !listEquals(old.g.columns, g.columns) ||
      old.now != now ||
      old.accent != accent ||
      old.selected != selected;
}

bool _isUnderway(_Geometry g, DateTime now) =>
    !now.isBefore(g.graph.start) && !now.isAfter(g.graph.end);

/// The times the grid marks: the finest step in [_kLabelMinutes] that
/// leaves room for a label at the current zoom.
Iterable<DateTime> _ticks(_Geometry g) sync* {
  final step = _kLabelMinutes.firstWhere(
    (minutes) => minutes * g.scale.pxPerMinute >= _kMinLabelGap,
    orElse: () => _kLabelMinutes.last,
  );
  final start = g.graph.start.toLocal();
  final midnight = DateTime(start.year, start.month, start.day);
  var tick = midnight.add(
    Duration(
      minutes: (start.difference(midnight).inMinutes ~/ step + 1) * step,
    ),
  );
  while (tick.isBefore(g.graph.end)) {
    yield tick;
    tick = tick.add(Duration(minutes: step));
  }
}

/// The time labels, the axis rule and the "now" dot, drawn in the pinned
/// strip left of the columns and shifted with the vertical [scroll].
class _AxisPainter extends CustomPainter {
  _AxisPainter(
    this.g,
    this.textStyle, {
    required this.scroll,
    required this.now,
    required this.accent,
  }) : super(repaint: scroll);

  final _Geometry g;

  /// The ambient text style, for its font: a painter inherits none.
  final TextStyle textStyle;
  final ScrollController scroll;
  final DateTime now;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = AppColors.white);
    canvas.translate(0, scroll.hasClients ? -scroll.offset : 0);
    _paintLabels(canvas);
    _paintRule(canvas);
    if (_isUnderway(g, now)) {
      canvas.drawCircle(
        Offset(_kAxisWidth - 2, g.y(now)),
        4,
        Paint()..color = accent,
      );
    }
  }

  void _paintLabels(Canvas canvas) {
    final line = Paint()
      ..color = AppColors.hairline
      ..strokeWidth = 1;
    var labelledTo = double.negativeInfinity;
    for (final tick in _ticks(g)) {
      final y = g.y(tick);
      canvas.drawLine(Offset(_kAxisWidth - 4, y), Offset(_kAxisWidth, y), line);
      // A stretch can push two ticks together; skip a label that would
      // overlap the one above.
      final local = tick.toLocal();
      final isMidnight = local.hour == 0 && local.minute == 0;
      final halfHeight = _kMinLabelGap / (isMidnight ? 2 : 4);
      if (y - halfHeight < labelledTo) continue;
      final label = TextPainter(
        text: TextSpan(
          // Where a day starts, which: the times under it are on that one.
          text: isMidnight
              ? '${formatWeekday(local)}\n${formatDayMonth(local)}'
              : formatTime(tick),
          style: textStyle
              .merge(TextFormats.tiny)
              .copyWith(color: AppColors.black),
        ),
        textAlign: TextAlign.right,
        textDirection: TextDirection.ltr,
      )..layout();
      final top = isMidnight ? y - label.height / 2 : y - 6;
      label.paint(canvas, Offset(_kAxisWidth - 8 - label.width, top));
      labelledTo = y + halfHeight;
    }
  }

  /// Solid where time is to scale and dotted where it was stretched to fit
  /// labels.
  void _paintRule(Canvas canvas) {
    final axis = Paint()
      ..color = AppColors.black.withValues(alpha: 0.3)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    const x = _kAxisWidth - 2;
    var y = _kTopPad;
    final bottom = _kTopPad + g.scale.height;
    for (final (from, to) in g.scale.stretchedSpans) {
      canvas.drawLine(Offset(x, y), Offset(x, _kTopPad + from), axis);
      canvas.drawPath(
        _GraphPainter._dashed(
          Path()
            ..moveTo(x, _kTopPad + from)
            ..lineTo(x, _kTopPad + to),
          dash: 1.5,
          gap: 3,
        ),
        axis,
      );
      y = _kTopPad + to;
    }
    canvas.drawLine(Offset(x, y), Offset(x, bottom), axis);
  }

  @override
  bool shouldRepaint(_AxisPainter old) =>
      old.g.graph != g.graph ||
      old.g.scale != g.scale ||
      old.now != now ||
      old.accent != accent ||
      old.scroll != scroll;
}
