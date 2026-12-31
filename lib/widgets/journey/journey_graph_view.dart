import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/foundation.dart' show listEquals, mapEquals, setEquals;
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/widgets.dart';

import '../../theme/ui_icons.dart';
import '../../models/itinerary.dart';
import '../../theme/app_colors.dart';
import '../../utils/color_utils.dart';
import '../../utils/duration_formatter.dart';
import '../../utils/arrive_by.dart';
import '../../utils/journey_colors.dart';
import '../../utils/hyphenation.dart';
import '../../utils/journey_graph.dart';
import '../../utils/journey_trouble.dart';
import '../../utils/leg_helper.dart';
import '../../utils/result_marks.dart';
import '../../utils/station_names.dart';
import '../../utils/place_clock.dart';
import '../../utils/time_utils.dart';
import '../../theme/text_formats.dart';
import '../time_text.dart';
import 'journey_bars.dart' show ChangeMark, kLostOpacity, rideInWords;
import 'journey_column_header.dart';

/// Room left of the first column for the hour labels.
const double _kAxisWidth = 44;

const double _kBarWidth = 44;
const double _kBarRadius = 6;

/// How much less than its height a name fits in: what adding up the scale can
/// be out by.
const double _kNameSlack = 0.01;

/// Station names are cut to this many characters, so the widest label is
/// known before laying out the columns.
const int _kMaxStationChars = 12;

/// Room kept between anything in one column and anything beside it at the
/// same time in the next: bars, station names, badges and arrivals.
const double _kSideMargin = 8;

/// Between a bar and a station's name beside it, where the way there shows.
const double _kNameAside = _kBarWidth / 2 + 10;

/// How round a way off or on a train that others stay on turns, and how far
/// from the bar it turns at least where it comes back under it.
const double _kTurnRadius = 18;
const double _kLeastTurn = _kBarWidth / 2 + 16;

/// Room kept between two columns' headers.
const double _kHeaderGap = 14;

/// The line under the headers.
const double _kHeaderRule = 1;

/// Room right of the last column.
const double _kRightPad = 8;

/// The time hung under each result's last ride.
const double _kArrivalWidth = 40;
const double _kArrivalHeight = 32;

/// The arrow that hangs the time under a ride that ends at the destination.
const double _kArrivalArrow = 14;

/// Between either end of a result and the time written there.
const double _kEndTimeGap = 2;

/// Kept between a time and the line of the time asked for under it.
const double _kLineGap = 6;

/// How much of what comes after the best fit is in view beside it, as a
/// search by arrival opens.
const double _kPeekAcross = 72;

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

/// Space above the first departure and below the last arrival, for the
/// labels that hang off either end, less how tall a station's name is there.
const double _kOverFirstName = _kDepartureHeight + _kStartNodeSize / 2 + 14;
const double _kUnderLastName = 44;

/// Behind what is written over the graph, so that lines do not run through it.
BoxDecoration get _plate => BoxDecoration(
  color: AppColors.white.withValues(alpha: 0.92),
  borderRadius: BorderRadius.circular(4),
);

/// Zoom bounds, in pixels per minute: from a whole day on one screen to a
/// few minutes filling it.
const double _kMinZoom = 0.2;
const double _kMaxZoom = 12;

/// Below this, two fingers count as side by side, and their vertical
/// distance says nothing about zoom.
const double _kMinPinchSpan = 24;

/// How far the lines of the grid reach into the axis, and how far left of the
/// graph its labels end.
const double _kTickLength = 4;
const double _kLabelInset = 8;

/// The least room between two time labels on the axis.
const double _kMinLabelGap = 28;

/// The steps the axis may label, finest first.
const List<int> _kLabelMinutes = [10, 15, 30, 60, 120, 180, 360];

/// How much of a ride's colour is left in its bar where the selected result
/// is not on it. The colour itself is kept at the bar's edge, and what is
/// written stays at full strength, so the other options can be read and
/// compared.
const double _kPaleOpacity = 0.2;

/// How much is left of a cancelled ride's wash and outline where the selected
/// result is not on it. Its name keeps its red.
const double _kPaleCancelled = 0.7;

/// How far the lines and nodes that join the rides off the selected result
/// fade: at full strength they would stand out more than the pale bars.
const double _kUnselectedOpacity = 0.35;

/// The edge of a pale bar in the ride's own colour, and how much of it
/// reaches out past the bar, into the room between two columns, to leave
/// what is written on the bar its own.
const double _kEdgeWidth = 5;
const double _kEdgeOut = 3;

/// How far the graph has to be pulled past its left or right edge to load
/// the results before or after it.
const double _kPullToLoad = 64;

/// Every change is drawn in this one colour: a change is no service, and a
/// spline in a line's colour would read as more of that line. Only one that is
/// missed or tight has the colour of that.
const Color _kChangeColor = kStreetLegColor;

/// Kept clear around the mark of a change that is missed or tight.
const double _kMarkGap = 3;

/// How wide a train is stood clear of the one that gets in after it has left:
/// so that the mark of the change between has its place.
const double _kLeastAside = _kBarWidth + ChangeMark.size + 2 * _kMarkGap;

/// Where a name goes that has such a mark between itself and the bar.
const double _kPastMark = _kLeastAside / 2 + ChangeMark.size / 2 + _kMarkGap;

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
/// In a search by arrival it opens at the best fit instead, see
/// [openingSpan], and a line runs across at the time asked for once there are
/// results past it, which are marked as too late.
///
/// What live data says is wrong is drawn with the signs of the trip's card: a
/// cancelled ride red and struck, the mark of a missed or tight change on its
/// spline, faint what nobody gets to any more. A change nobody makes stops at
/// its mark: a train that has left before the one to it gets in stands beside
/// that, as nothing leads back in time.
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
    this.marks = ResultMarks.none,
    this.troubles = const {},
    this.arriveBy,
    this.arriveByTz,
  });

  final JourneyGraph graph;

  /// Results already saved, by column: the plan's letter, or '' for a trip
  /// saved on its own. Shown in the column's header, so saving one marks it
  /// where it is.
  final Map<int, String> planLetters;

  /// Which results stand out among the others: said in their headers, and
  /// on the duration or the arrival it is about.
  final ResultMarks marks;

  /// What is wrong with the results, by column; nothing for one left out.
  final Map<int, JourneyTrouble> troubles;

  /// The time the results were asked to arrive by; null for a search by
  /// departure, and for anything that is no search.
  final DateTime? arriveBy;

  /// The time zone [arriveBy] was asked for in: that of the destination.
  final String? arriveByTz;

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

  /// What the columns are headed by, and how tall that is, less the row of
  /// plan labels.
  List<JourneyColumnHeader> _headers = const [];
  double _headerHeight = 0;

  /// The row of plan labels, or nothing while no column is a plan. It lies
  /// over the top of the graph, in the room [_topPad] leaves above the
  /// first departure, so saving the first plan moves nothing.
  double _planRowHeight = 0;

  /// Null until fitted to the height available.
  double? _pxPerMinute;

  /// The zoom it was fitted at, which the columns are spaced for.
  double? _fittedPxPerMinute;
  late GraphScale _scale;

  /// Down to when it was fitted, in a search by arrival: the graph reaches at
  /// least that far, past the last arrival, so the time asked for has its
  /// place on screen before anything late is there.
  DateTime? _fittedDownTo;

  /// Text widths, measured once per graph.
  final Map<String, double> _textWidths = {};

  /// The last spacing worked out, and what it was worked out for.
  (double, RideBadges, String)? _spacedFor;
  _Columns _columns = (xs: const [], width: 0, aside: const {});

  /// The room it was last laid out in, and whether the copy button has
  /// just been tapped.
  Size _size = Size.zero;
  bool _copied = false;

  final Map<int, Offset> _pointers = {};
  double? _pinchStartSpan;
  double _pinchStartZoom = 1;
  DateTime? _pinchTime;
  double _pinchFocus = 0;

  bool _isTooLate(int column) {
    final by = widget.arriveBy;
    return by != null && isTooLate(graph.itineraries[column], by: by);
  }

  /// Where a line parts what is too late from what is not: at the time asked
  /// for, once anything is late. None when that is before all of them, off
  /// the graph.
  DateTime? get _lateFrom {
    final by = widget.arriveBy;
    if (by == null || by.isBefore(graph.start)) return null;
    return graph.itineraries.any((it) => isTooLate(it, by: by)) ? by : null;
  }

  /// [_lateFrom] with the room the arrivals before it need for their times,
  /// which grows with the text.
  GraphLine? get _lateLine {
    final time = _lateFrom;
    if (time == null) return null;
    final text = TextPainter(
      text: TextSpan(
        text: '00:00',
        style: DefaultTextStyle.of(context).style.merge(TextFormats.caption),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: _kArrivalWidth);
    final badged = _badges.keys;
    return GraphLine(
      time,
      roomBelow: (arrival) =>
          _kEndTimeGap +
          _arrivalDrop(arrival, badged) +
          (arrival.hasStreetLeg ? 0 : _kArrivalArrow) +
          text.height +
          _zoneRoom(arrival) +
          _kLineGap,
    );
  }

  /// Fits the zoom to [height]: to the first result to arrive, or, in a
  /// search by arrival, to the best fit, which it then goes to.
  double _fit(double height, RideBadges badges) {
    final by = widget.arriveBy;
    if (by == null) {
      _fittedDownTo = null;
      return graph.fitPxPerMinute(graph.firstArrival, height, badges: badges);
    }
    final span = openingSpan(
      graph.itineraries[selected],
      graph.itineraries,
      by: by,
    );
    _fittedDownTo = span.until;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _goTo(span);
    });
    return graph.fitPxPerMinute(
      span.until,
      height,
      from: span.from,
      badges: badges,
      line: _lateLine,
    );
  }

  /// Brings [span] into view, and the selected result to the right edge with
  /// what comes after it looking in.
  void _goTo(({DateTime from, DateTime until}) span) {
    if (!_scroll.hasClients || !_across.hasClients) return;
    final down = _scroll.position;
    final until = _topPad + _scale.yOf(span.until) + _bottomPad;
    final top = math.max(_scale.yOf(span.from), until - down.viewportDimension);
    _scroll.jumpTo(top.clamp(0.0, down.maxScrollExtent));
    final right = _columns.xs[selected] + _kBarWidth / 2 + _kPeekAcross;
    _across.jumpTo(
      (right - _size.width).clamp(0.0, _across.position.maxScrollExtent),
    );
  }

  /// The moment to hold still as a page more comes in, and how far down the
  /// screen it is: the time asked for while it is in view, which the results
  /// around it are read against, else what is at the top.
  ({DateTime time, double at}) _momentToKeep() {
    final offset = _scroll.hasClients ? _scroll.offset : 0.0;
    if (widget.arriveBy case final by?) {
      final at = _topPad + _scale.yOf(by) - offset;
      final isInView = at > 0 && at < _size.height - _headerHeight;
      if (isInView) return (time: by, at: at);
    }
    return (time: _scale.timeAt(offset - _topPad), at: 0);
  }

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
    // A page more of the same results: keep the zoom, and keep a moment in
    // view and the first result shown before where they were.
    final (:time, :at) = _momentToKeep();
    final x = _columns.xs.isEmpty ? 0.0 : _columns.xs.first;
    final across = _across.hasClients ? _across.offset : 0.0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_scroll.hasClients) {
        final position = _scroll.position;
        _scroll.jumpTo(
          (_topPad + _scale.yOf(time) - at).clamp(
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
      _pinchTime = _scale.timeAt(_scroll.offset + _pinchFocus - _topPad);
    });
  }

  void _updatePinch() {
    final [a, b] = _pointers.values.toList();
    final span = math.max((a.dy - b.dy).abs(), _kMinPinchSpan);
    final zoom = (_pinchStartZoom * span / _pinchStartSpan!).clamp(
      _kMinZoom,
      _kMaxZoom,
    );
    final scale = GraphScale(graph, zoom, badges: _badges, line: _lateLine);
    final offset = _topPad + scale.yOf(_pinchTime!) - _pinchFocus;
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

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        _size = constraints.biggest;
        _nameRides(context);
        _headColumns(context);
        final implicit = _implicitlyLocked;
        final badges = _badges;
        final lateLine = _lateLine;
        final zoom = _pxPerMinute ??= _fittedPxPerMinute = _fit(
          constraints.maxHeight - _headerHeight - _topPad - _bottomPad,
          badges,
        );
        _scale = GraphScale(graph, zoom, badges: badges, line: lateLine);
        final columns = _spaceColumns(context, badges);
        final geometry = _Geometry(
          graph,
          columns,
          _scale,
          topPad: _topPad,
          turns: _turns,
        );
        final settingOff = _settingOff(geometry, badges.keys);
        final links = {
          for (final change in graph.changes)
            change: _linkOf(geometry, change, badges.keys),
        };
        // Never narrower than the screen: the graph keeps to the left, and
        // the grid runs on to the edge.
        final width = math.max(columns.width, constraints.maxWidth);
        final header = Container(
          width: width,
          height: _headerHeight + _planRowHeight,
          decoration: BoxDecoration(
            color: AppColors.white,
            border: Border(bottom: BorderSide(color: AppColors.hairline)),
          ),
          child: Stack(
            children: [
              for (var i = 0; i < graph.columnCount; i++)
                _columnHeader(geometry, i),
              for (var i = 1; i < graph.columnCount; i++)
                _headerDivider(geometry, i),
            ],
          ),
        );
        final graphHeight = switch (_fittedDownTo) {
          final time? => math.max(_scale.height, _scale.yOf(time)),
          null => _scale.height,
        };
        final canvas = SizedBox(
          width: width,
          height: _topPad + graphHeight + _bottomPad,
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
                    lateFrom: lateLine?.time,
                    links: links,
                    settingOff: settingOff,
                    lostEnds: {
                      for (final arrival in graph.arrivals)
                        if (_isArrivalLost(arrival)) arrival,
                    },
                  ),
                ),
              ),
              ..._layer(geometry, badges.keys, implicit, onSelected: false),
              ..._changeMarks(links, settingOff, onSelected: false),
              ..._streetTimes(geometry, badges.keys),
              ..._layer(geometry, badges.keys, implicit, onSelected: true),
              ..._changeMarks(links, settingOff, onSelected: true),
            ],
          ),
        );
        final body = SizedBox(
          width: width,
          height: constraints.maxHeight,
          child: Stack(
            children: [
              Positioned.fill(
                top: _headerHeight,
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
              header,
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
            _axis(geometry, accent, lateLine?.time),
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
  Widget _axis(_Geometry g, Color accent, DateTime? lateFrom) => Positioned(
    left: 0,
    top: _headerHeight + _planRowHeight,
    bottom: 0,
    width: _kAxisWidth,
    child: IgnorePointer(
      child: ClipRect(
        child: CustomPaint(
          painter: _AxisPainter(
            g,
            DefaultTextStyle.of(context).style,
            scroll: _scroll,
            covered: _planRowHeight,
            now: widget.now ?? DateTime.now(),
            accent: accent,
            lateFrom: lateFrom,
            lateTz: widget.arriveByTz,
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
                            left ? UiIcons.earlier : UiIcons.later,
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
                _copied ? UiIcons.check : UiIcons.copy,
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
    final g = _Geometry(
      graph,
      _columns,
      _scale,
      topPad: _topPad,
      turns: _turns,
    );
    return {
      'view': {
        'width': _size.width,
        'height': _size.height,
        'devicePixelRatio': MediaQuery.maybeDevicePixelRatioOf(context),
        'textScale': MediaQuery.maybeTextScalerOf(context)?.scale(1),
      },
      'arriveBy': widget.arriveBy?.toIso8601String(),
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

  double _textWidth(
    BuildContext context,
    String text,
    TextStyle style, {
    TextScaler scaler = TextScaler.noScaling,
  }) => _textWidths.putIfAbsent(
    '${scaler.scale(style.fontSize!)}|$text',
    () => (TextPainter(
      text: TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout()).width,
  );

  /// Fills [_headers], [_headerHeight] and [_planRowHeight].
  void _headColumns(BuildContext context) {
    final hasPlanRow = widget.planLetters.isNotEmpty;
    _headers = [
      for (final (i, itinerary) in graph.itineraries.indexed)
        JourneyColumnHeader(
          itinerary: itinerary,
          hasPlanRow: hasPlanRow,
          marks: widget.marks.of(itinerary),
          isSelected: i == selected,
          planLetter: widget.planLetters[i],
          isTooLate: _isTooLate(i),
          trouble: _troubleOf(i).inWords(now: widget.now ?? DateTime.now()),
        ),
    ];
    _headerHeight =
        JourneyColumnHeader.heightFor(MediaQuery.textScalerOf(context)) +
        _kHeaderRule;
    _planRowHeight = hasPlanRow ? JourneyColumnHeader.planRowHeight : 0;
  }

  double _stationWidth(BuildContext context, GraphStation station) =>
      _textWidth(
        context,
        stationLabel(station.name),
        _StationMarker.textStyle(AppColors.black),
        scaler: MediaQuery.textScalerOf(context),
      ) +
      _StationMarker.chrome(locked: locks.stationKeys.contains(station.key));

  /// How tall a station's name is at the rider's text size, and the room that
  /// takes with what keeps it off the ride.
  double get _nameHeight =>
      _StationMarker.heightIn(MediaQuery.textScalerOf(context));
  double get _nameRoom => _nameHeight + 1;

  /// Above the first departure and below the last arrival.
  double get _topPad => _kOverFirstName + _nameHeight;
  double get _bottomPad => _kUnderLastName + _nameHeight;

  /// How far from each ride's middle a way round its end turns down: past the
  /// name there.
  Map<GraphRide, double> get _turns => {
    for (final ride in graph.rides)
      ride: [
        for (final name in graph.stationNames)
          if (name.ride == ride && name.isUnderBar)
            _stationWidth(context, name.station) / 2 + _kLineGap,
      ].fold(_kLeastTurn, math.max),
  };

  /// The box of [name], across from the middle of what it is centred on and
  /// down by [y].
  Rect _nameBox(
    GraphStationName name,
    double Function(DateTime) y,
    Set<String> badged,
  ) {
    final width = _stationWidth(context, name.station);
    final isMissed =
        name.side != 0 &&
        graph.changes.any(
          (change) =>
              change.from == name.ride &&
              change.off.endTime.isAtSameMomentAs(name.time) &&
              _runsBack(change),
        );
    final left = switch (name) {
      GraphStationName(span: _?) => -width / 2,
      // Past the mark, which is right beside the bar.
      GraphStationName(side: > 0) => isMissed ? _kPastMark : _kNameAside,
      _ => -width - (isMissed ? _kPastMark : _kNameAside),
    };
    final at = y(name.time);
    final top = name.side != 0
        ? at - _nameHeight / 2 - (isMissed ? ChangeMark.size / 2 : 0)
        : name.above
        ? at - _nameRoom
        : at + 1 + _badgeDrop(name, badged);
    return Rect.fromLTWH(left, top, width, _nameHeight);
  }

  /// How far [name] moves down past the lock badge on the bar over it.
  static double _badgeDrop(GraphStationName name, Set<String> badged) =>
      name.isUnderBar && badged.contains(name.ride.key)
      ? _LockBadge.overhang
      : 0;

  /// Column centres, from the axis: each column only as far from the last
  /// as what sits beside it at the same time needs.
  ///
  /// Worked out at the zoom the graph opened at, and kept while zooming in,
  /// where things only move further apart; zooming out past it, where they
  /// can come side by side, spaces them again.
  _Columns _spaceColumns(BuildContext context, RideBadges badges) {
    final zoom = math.min(_pxPerMinute!, _fittedPxPerMinute ?? _pxPerMinute!);
    final scaler = MediaQuery.textScalerOf(context);
    final headers = [
      for (final header in _headers)
        header.widthBy(
          (text, format) => _textWidth(context, text, format, scaler: scaler),
        ),
    ];
    // Locked stations, whose names grow a lock.
    final key = (
      zoom,
      badges,
      '${(locks.stationKeys.toList()..sort()).join('|')}'
          '#${headers.join(',')}'
          '#${_markedDepartures.map(graph.departures.indexOf).join(',')}',
    );
    if (_spacedFor == key) return _columns;
    final scale = zoom == _pxPerMinute
        ? _scale
        : GraphScale(graph, zoom, badges: badges, line: _lateLine);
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
    for (final name in graph.stationNames) {
      final box = _nameBox(name, y, badges.keys);
      boxes.add(
        GraphBox(
          name.span ?? name.ride,
          left: -box.left,
          right: box.right,
          top: box.top,
          bottom: box.bottom,
        ),
      );
    }
    // The ways off a train that others stay on, so that no other name is on
    // them: down in a column of their own, or round the end of the bar.
    for (final change in graph.changes) {
      if (change.isAtEnd) continue;
      final column = graph.columnOf(change);
      final reach = _turns[change.from]! + _kEdgeOut;
      final isLeft = graph.sideOf(change) < 0;
      boxes.add(
        GraphBox(
          column ?? change.from,
          left: column != null
              ? _kEdgeOut
              : isLeft
              ? reach
              : 0,
          right: column != null
              ? _kEdgeOut
              : isLeft
              ? 0
              : reach,
          top: y(change.off.endTime),
          bottom: y(change.on.startTime),
        ),
      );
    }
    for (final arrival in graph.arrivals) {
      final at =
          y(arrival.time) + _kEndTimeGap + _arrivalDrop(arrival, badges.keys);
      boxes.add(
        GraphBox(
          arrival,
          left: _endWidth(arrival) / 2,
          right: _endWidth(arrival) / 2,
          top: at,
          bottom: at + _arrivalHeight(arrival),
        ),
      );
    }
    for (final departure in graph.departures) {
      final at = y(departure.time) - _kEndTimeGap - _departureLift(departure);
      boxes.add(
        GraphBox(
          departure,
          left: _endWidth(departure) / 2,
          right: _endWidth(departure) / 2,
          top: at - _departureHeight(departure),
          bottom:
              y(departure.time) +
              (departure.hasStreetLeg ? _kStartNodeSize / 2 : 0),
        ),
      );
    }
    final markedDepartures = _markedDepartures;
    for (final departure in markedDepartures) {
      if (departure.hasStreetLeg) continue;
      boxes.add(
        GraphBox(
          departure.ride,
          left: 0,
          right: _kBarWidth / 2 + _kMarkGap + ChangeMark.size,
          top: y(departure.rideTime),
          bottom: y(departure.rideTime) + ChangeMark.size,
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
              _streetTimeGap(isMarked: markedDepartures.contains(end)) +
              _textWidth(context, text, _streetTimeStyle),
          top: mid - _kStreetTimeHeight / 2,
          bottom: mid + _kStreetTimeHeight / 2,
        ),
      );
    }

    final aside = _setAside(boxes);
    for (final (i, box) in boxes.indexed) {
      final by = aside[box.span];
      if (by == null) continue;
      boxes[i] = GraphBox(
        box.span,
        left: box.left - by,
        right: box.right + by,
        top: box.top,
        bottom: box.bottom,
      );
    }

    final xs = packColumns(
      graph.columnCount,
      boxes,
      minGaps: [
        0,
        for (var i = 1; i < graph.columnCount; i++)
          (headers[i - 1] + headers[i]) / 2 + _kHeaderGap,
      ],
      margin: _kSideMargin,
    );

    // Shifted so whatever reaches furthest left clears the axis.
    double centreOf(GraphSpan span) =>
        (xs[span.firstColumn] + xs[span.lastColumn]) / 2;
    var leftmost = 0.0, rightmost = 0.0;
    for (var i = 0; i < xs.length; i++) {
      leftmost = math.min(leftmost, xs[i] - headers[i] / 2);
      rightmost = math.max(rightmost, xs[i] + headers[i] / 2);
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
      aside: aside,
    );
  }

  /// How far right of its columns' centre each ride stands that would lie on
  /// the one before it, having left before that gets in, and what follows it
  /// there: as far as [boxes] need. Where another change turns back in time on
  /// the way, back in the middle.
  Map<GraphSpan, double> _setAside(List<GraphBox> boxes) {
    final rides = <GraphRide>{};
    for (final change in graph.changes) {
      if (change.from.slot != change.to.slot) continue;
      if (_runsBack(change) != rides.contains(change.from)) {
        rides.add(change.to);
      }
    }
    if (rides.isEmpty) return const {};
    bool isAside(GraphSpan span) => switch (span) {
      GraphEnd(:final ride, :final slot) =>
        rides.contains(ride) && slot == ride.slot,
      _ => rides.contains(span),
    };
    final bySlot = <double, double>{};
    for (final box in boxes.where((box) => isAside(box.span))) {
      final slot = box.span.slot;
      for (final other in boxes) {
        if (other.span.slot != slot || isAside(other.span)) continue;
        if (!box.overlapsInTime(other)) continue;
        bySlot[slot] = math.max(
          bySlot[slot] ?? _kLeastAside,
          other.right + box.left + _kSideMargin,
        );
      }
    }
    return {
      for (final span in <GraphSpan>[
        ...rides,
        ...graph.departures,
        ...graph.arrivals,
      ])
        if (isAside(span)) span: bySlot[span.slot] ?? _kLeastAside,
    };
  }

  JourneyTrouble _troubleOf(int column) =>
      widget.troubles[column] ?? JourneyTrouble.none;

  /// Whether what several [columns] share is drawn as it [isIn] one of them: as
  /// in the selected one, or where that is none of them, when it is so in all.
  bool _isSo(List<int> columns, bool Function(int column) isIn) =>
      columns.contains(selected) ? isIn(selected) : columns.every(isIn);

  bool _isArrivalLost(GraphArrival arrival) =>
      _isSo(arrival.itineraries, (i) => _troubleOf(i).isArrivalLost);

  /// Whether nobody gets on or off any more where [name] is.
  bool _isPlaceLost(GraphStationName name) => _isSo(name.itineraries, (i) {
    final trouble = _troubleOf(i);
    final leg = name.ride.legOf(i);
    return trouble.lost.contains(leg) ||
        !name.above && trouble.broken?.cancelled == leg;
  });

  /// How [ride] is drawn for those of its results in [columns].
  _RideLook _lookOf(GraphRide ride, Iterable<int> columns) {
    final isCancelled = columns.any((i) => ride.legOf(i).cancelled);
    return (
      isCancelled: isCancelled,
      // A cancelled ride is red, and that says it.
      isLost:
          !isCancelled &&
          columns.every((i) => _troubleOf(i).lost.contains(ride.legOf(i))),
    );
  }

  /// Of the way to [ride] in [column], from the ride before or, where it is the
  /// first, from where the journey starts.
  _ChangeState _stateFor(GraphRide ride, int column) {
    final trouble = _troubleOf(column);
    final onto = ride.legOf(column);
    if (trouble.missed == onto) return _ChangeState.missed;
    if (trouble.caught.contains(onto) ||
        trouble.tight.any((tight) => tight.departing == onto)) {
      return _ChangeState.tight;
    }
    // Nobody changes to a train that doesn't run.
    return trouble.lost.contains(onto) || trouble.broken?.cancelled == onto
        ? _ChangeState.lost
        : _ChangeState.fine;
  }

  /// Of the way to [ride] that [columns] go: as the selected result has it; of
  /// several others, the worst.
  _ChangeState _stateOf(GraphRide ride, List<int> columns) {
    if (columns.contains(selected)) return _stateFor(ride, selected);
    final states = {for (final i in columns) _stateFor(ride, i)};
    return [
          _ChangeState.missed,
          _ChangeState.tight,
          _ChangeState.fine,
        ].where(states.contains).firstOrNull ??
        _ChangeState.lost;
  }

  /// The changes with a mark on them, whichever result is selected.
  Set<GraphChange> get _markedChanges => {
    for (final change in graph.changes)
      if (change.itineraries.any((i) => _stateFor(change.to, i).isMarked))
        change,
  };

  /// The ways to a first ride with a mark on them, whichever result is selected.
  Set<GraphDeparture> get _markedDepartures => {
    for (final departure in graph.departures)
      if (departure.itineraries.any(
        (i) => _stateFor(departure.ride, i).isMarked,
      ))
        departure,
  };

  /// How those are drawn that are missed or tight.
  Map<GraphDeparture, _Link> _settingOff(_Geometry g, Set<String> badged) => {
    for (final departure in _markedDepartures)
      if (_stateOf(departure.ride, departure.itineraries) case final state
          when state.isMarked)
        departure: (
          state: state,
          mark: departure.hasStreetLeg
              ? g.onWayTo(departure, _streetTimeY(departure, g.y, badged))
              // The ride leaves before the way to it starts.
              : g.besideStart(departure),
          runsBack: false,
        ),
  };

  /// Whether [change] is to a ride that leaves before the one to it gets in.
  /// Where both are at one moment, there is no room for its mark between them.
  bool _runsBack(GraphChange change) {
    final off = change.off.endTime, on = change.on.startTime;
    return on.isBefore(off) ||
        on.isAtSameMomentAs(off) && _markedChanges.contains(change);
  }

  _Link _linkOf(_Geometry g, GraphChange change, Set<String> badged) {
    final state = _stateOf(change.to, change.itineraries);
    if (_runsBack(change)) {
      return (state: state, mark: g.besideBoth(change), runsBack: true);
    }
    final name = _nameRoom;
    final isNamedOver = graph.isNamedAtBoarding(change);
    final top =
        g.y(change.off.endTime) +
        (isNamedOver ? 0 : name) +
        (change.isAtEnd && badged.contains(change.from.key)
            ? _LockBadge.overhang
            : 0);
    final bottom =
        g.y(change.on.startTime) -
        (isNamedOver || change.changesStation ? name : 0);
    return (
      state: state,
      mark: g.onCurve(change, (top + bottom) / 2),
      runsBack: false,
    );
  }

  /// The marks of the card on the ways to a ride that are missed or tight.
  List<Widget> _changeMarks(
    Map<GraphChange, _Link> links,
    Map<GraphDeparture, _Link> settingOff, {
    required bool onSelected,
  }) => [
    for (final MapEntry(key: change, value: link) in links.entries)
      if (link.state.isMarked &&
          _isOnSelected(change.itineraries) == onSelected)
        _mark(link, missed: 'Change likely missed', tight: 'Tight change'),
    for (final MapEntry(key: departure, value: link) in settingOff.entries)
      if (_isOnSelected(departure.itineraries) == onSelected)
        _mark(
          link,
          missed: 'First ride likely missed',
          tight: 'Tight for the first ride',
        ),
  ];

  static Widget _mark(
    _Link link, {
    required String missed,
    required String tight,
  }) {
    final isMissed = link.state == _ChangeState.missed;
    return Positioned(
      left: link.mark.dx - ChangeMark.size / 2,
      top: link.mark.dy - ChangeMark.size / 2,
      child: IgnorePointer(
        child: Semantics(
          label: isMissed ? missed : tight,
          excludeSemantics: true,
          child: ChangeMark(isMissed: isMissed),
        ),
      ),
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

  bool _isOnSelected(List<int> itineraries) => itineraries.contains(selected);

  /// What is drawn of the selected result, or of all the others. Where two
  /// results leave each other and meet again, their bars can lie on one
  /// another: the selected one is drawn last, so nothing covers it.
  List<Widget> _layer(
    _Geometry g,
    Set<String> badged,
    Set<String> implicit, {
    required bool onSelected,
  }) {
    final accent = AppColors.accentOf(context);
    bool isIn(List<int> itineraries) =>
        _isOnSelected(itineraries) == onSelected;
    final rides = graph.rides.where((ride) => isIn(ride.itineraries));
    final departures = graph.departures.where((end) => isIn(end.itineraries));
    final arrivals = graph.arrivals.where((end) => isIn(end.itineraries));
    return [
      for (final ride in rides)
        _rideBar(g, ride, accent, badged: badged.contains(ride.key)),
      for (final name in _stationNames(g, badged))
        if (isIn(name.itineraries)) _stationMarker(name, accent),
      for (final ride in rides)
        if (_lockOf(ride, implicit) case final lock?)
          _lockBadge(g, ride, lock, accent),
      for (final end in [...departures, ...arrivals])
        if (end.hasStreetLeg) _endNode(g, end),
      for (final departure in departures)
        if (!_isWrittenOver(g, departure, graph.departures))
          _departureLabel(g, departure),
      for (final arrival in arrivals)
        if (!_isWrittenOver(g, arrival, graph.arrivals))
          _arrivalLabel(g, arrival),
    ];
  }

  /// Whether the selected result's time, among [ends], is written where
  /// that of [end] would be: one over the other, neither can be read.
  bool _isWrittenOver(_Geometry g, GraphEnd end, List<GraphEnd> ends) =>
      !_isOnSelected(end.itineraries) &&
      ends.any(
        (other) =>
            _isOnSelected(other.itineraries) &&
            (g.x(other) - g.x(end)).abs() <
                (_endWidth(other) + _endWidth(end)) / 2 &&
            (g.y(other.time) - g.y(end.time)).abs() < _kDepartureHeight,
      );

  Widget _columnHeader(_Geometry g, int column) {
    // As wide as the room either side, for something to tap.
    final xs = g.columns;
    final room = [
      if (column > 0) xs[column] - xs[column - 1],
      if (column < xs.length - 1) xs[column + 1] - xs[column],
    ].fold(double.infinity, math.min);
    final width = room.isFinite ? room : 80.0;
    return Positioned(
      left: xs[column] - width / 2,
      top: 0,
      bottom: 0,
      width: width,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onSelect(column),
        child: _headers[column],
      ),
    );
  }

  /// A hairline between [column]'s header and the one before it.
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
    marked: _markedChanges,
    markRoom: ChangeMark.size + 2 * _kMarkGap,
    nameRoom: _nameRoom,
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
    final all = ride.itineraries;
    final others = [
      for (final i in all)
        if (i != selected) i,
    ];
    final look = _lookOf(ride, all.contains(selected) ? [selected] : all);
    final bar = _RideBar(
      ride: ride,
      name: _names[ride.key]!,
      color: color,
      height: height,
      badged: badged,
      ridden: _ridden(g, ride),
      nameIn: _nameIn(g, ride),
      look: look,
      othersLook: _lookOf(ride, others),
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
        child: look.isCancelled
            ? Semantics(
                label: rideInWords(ride.leg.withCancelled()),
                excludeSemantics: true,
                child: bar,
              )
            : bar,
      ),
    );
  }

  /// The stretch of [ride]'s bar the selected result is on the train for,
  /// from the bar's top: others may get on before it or off after it. Null
  /// when it takes another ride.
  _Stretch? _ridden(_Geometry g, GraphRide ride) {
    if (!ride.itineraries.contains(selected)) return null;
    final own = ride.legOf(selected), top = g.y(ride.start);
    return (from: g.y(own.startTime) - top, to: g.y(own.endTime) - top);
  }

  /// Where on [ride]'s bar its name goes, from the bar's top: clear of the
  /// stops others get off or on at, and where the selected result is on the
  /// train if it is. The scale makes room for it.
  _Stretch _nameIn(_Geometry g, GraphRide ride) {
    final top = g.y(ride.start);
    final own = ride.itineraries.contains(selected)
        ? ride.legOf(selected)
        : null;
    final from = own?.startTime ?? ride.start;
    final to = own?.endTime ?? ride.end;
    final gaps = <_Stretch>[
      for (final gap in graph.gapsOn(ride, from, to))
        (
          from: g.y(gap.from) - top + (gap.under ? _nameRoom : 0),
          to: g.y(gap.to) - top - (gap.over ? _nameRoom : 0),
        ),
    ];
    final height = _nameHeights[ride.key]! - _kNameSlack;
    return gaps.firstWhere(
      (gap) => gap.to - gap.from >= height,
      orElse: () =>
          gaps.reduce((a, b) => b.to - b.from > a.to - a.from ? b : a),
    );
  }

  /// Where each station is named, and for which results.
  List<_StationName> _stationNames(_Geometry g, Set<String> badged) => [
    for (final name in graph.stationNames)
      (
        station: name.station,
        itineraries: name.itineraries,
        box: _nameBox(
          name,
          g.y,
          badged,
        ).translate(g.x(name.span ?? name.ride), 0),
        isLost: _isPlaceLost(name),
      ),
  ];

  Widget _stationMarker(_StationName name, Color accent) => Positioned.fromRect(
    rect: name.box,
    child: _StationMarker(
      station: name.station,
      isLost: name.isLost,
      locked: locks.stationKeys.contains(name.station.key),
      accent: accent,
      onTap: _tap(
        name.itineraries,
        onStationTap == null ? null : () => onStationTap!(name.station),
      ),
    ),
  );

  /// How far the departure time sits above the time it marks: clear of the
  /// start node, or of the station name over the first ride.
  double _departureLift(GraphDeparture departure) =>
      departure.hasStreetLeg ? _kStartNodeSize / 2 : _nameRoom;

  /// How far the arrival time sits below the time it marks: clear of the
  /// station name under the last ride, and its lock badge, when the result
  /// arrives as the ride gets in.
  double _arrivalDrop(GraphArrival arrival, Set<String> badged) =>
      arrival.hasStreetLeg
      ? _kStartNodeSize / 2
      : _nameRoom +
            (!arrival.besideRide && badged.contains(arrival.ride.key)
                ? _LockBadge.overhang
                : 0);

  /// When the results leave, over where they set off: on the axis's level
  /// for that time.
  Widget _departureLabel(_Geometry g, GraphDeparture departure) {
    return Positioned(
      left: g.x(departure) - _endWidth(departure) / 2,
      top:
          g.y(departure.time) -
          _kEndTimeGap -
          _departureLift(departure) -
          _departureHeight(departure),
      width: _endWidth(departure),
      height: _departureHeight(departure),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _tap(departure.itineraries, null),
        child: Align(
          alignment: Alignment.topCenter,
          child: _endTime(departure, AppColors.black),
        ),
      ),
    );
  }

  /// What the zone under the time at [end] takes, where it has one, and the
  /// time with it.
  double _zoneRoom(GraphEnd end) =>
      _zoneOf(end) == null ? 0 : ZoneSign.heightIn(context);
  String? _zoneOf(GraphEnd end) =>
      _zoneOnGraph(end.time, tz: end.tz, axisTz: _axisTzOf(graph));

  /// How wide the time at [end] is: as its zone, where that is longer.
  double _endWidth(GraphEnd end) => switch (_zoneOf(end)) {
    final zone? => math.max(
      _kArrivalWidth,
      _textWidth(context, zone, zoneSignStyle()) + 2,
    ),
    null => _kArrivalWidth,
  };
  double _departureHeight(GraphDeparture departure) =>
      _kDepartureHeight + _zoneRoom(departure);
  double _arrivalHeight(GraphArrival arrival) =>
      _kArrivalHeight + _zoneRoom(arrival);

  /// When the results leave or get in, by the clock there, clear of the line
  /// of the time asked for where that runs behind it.
  Widget _endTime(GraphEnd end, Color color, {bool isLost = false}) {
    final said = clockDigits(end.time, tz: end.tz);
    final digits = Text(
      said,
      textAlign: TextAlign.center,
      semanticsLabel: isLost ? '$said, likely missed' : null,
      style: TextFormats.caption.copyWith(
        color: color,
        decoration: isLost ? TextDecoration.lineThrough : null,
        decorationColor: color,
      ),
    );
    final zone = _zoneOf(end);
    final time = zone == null
        ? digits
        : FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [digits, ZoneSign(zone)],
            ),
          );
    if (_lateFrom == null) return time;
    return DecoratedBox(decoration: _plate, child: time);
  }

  /// Where a result sets off on its way to the first ride, or gets in on
  /// its way from the last: a circle with what that way is made by.
  Widget _endNode(_Geometry g, GraphEnd end) {
    // Faded into the page rather than see-through, so the line that ends
    // here does not show in it.
    final isLost = end is GraphArrival && _isArrivalLost(end);
    final color = end.itineraries.contains(selected) && !isLost
        ? kStreetLegColor
        : Color.lerp(AppColors.white, kStreetLegColor, _kUnselectedOpacity)!;
    return Positioned(
      left: g.x(end) - _kStartNodeSize / 2,
      top: g.y(end.time) - _kStartNodeSize / 2,
      width: _kStartNodeSize,
      height: _kStartNodeSize,
      child: GestureDetector(
        onTap: _tap(end.itineraries, null),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.white,
            shape: BoxShape.circle,
            border: Border.all(color: color, width: 2),
          ),
          child: Icon(
            switch (end.riddenLeg) {
              final leg? => legIcon(leg),
              null => UiIcons.walking,
            },
            size: 12,
            color: color,
          ),
        ),
      ),
    );
  }

  /// Where the time a street leg takes is written: halfway between the
  /// node at [end] and the station name at the ride.
  double _streetTimeY(
    GraphEnd end,
    double Function(DateTime) y,
    Set<String> badged,
  ) {
    const node = _kStartNodeSize / 2;
    final name = _nameRoom;
    if (end is GraphDeparture) {
      return (y(end.time) + node + y(end.rideTime) - name) / 2;
    }
    // Under a locked ride, the name hangs below its badge.
    final badge = badged.contains(end.ride.key) && !end.isPartway
        ? _LockBadge.overhang
        : 0.0;
    return (y(end.rideTime) + badge + name + y(end.time) - node) / 2;
  }

  /// From the middle of a street leg to the time it takes: clear of the mark
  /// where it has one there.
  static double _streetTimeGap({required bool isMarked}) =>
      isMarked ? ChangeMark.size / 2 + _kMarkGap : _kStreetTimeGap;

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
    final marked = _markedDepartures;
    final shown = <Widget>[];
    for (final end in [...graph.departures, ...graph.arrivals]) {
      final text = _streetTimeText(end);
      if (text == null) continue;
      final box = Rect.fromLTWH(
        (end.besideRide ? g.x(end) : (g.x(end) + g.x(end.ride)) / 2) +
            _streetTimeGap(isMarked: marked.contains(end)),
        _streetTimeY(end, g.y, badged) - _kStreetTimeHeight / 2,
        _textWidth(context, text, _streetTimeStyle),
        _kStreetTimeHeight,
      );
      if (taken.any(box.overlaps)) continue;
      taken.add(box);
      final isLost = end is GraphArrival && _isArrivalLost(end);
      shown.add(_streetTime(text, box, isLost: isLost));
    }
    return shown;
  }

  /// Where the labels naming things sit: station names, the times results
  /// leave and get in, end nodes and lock badges.
  List<Rect> _namingLabels(_Geometry g, Set<String> badged) => [
    for (final name in _stationNames(g, badged)) name.box,
    for (final departure in graph.departures)
      Rect.fromLTWH(
        g.x(departure) - _endWidth(departure) / 2,
        g.y(departure.time) -
            _kEndTimeGap -
            _departureLift(departure) -
            _departureHeight(departure),
        _endWidth(departure),
        _departureHeight(departure),
      ),
    for (final arrival in graph.arrivals)
      Rect.fromLTWH(
        g.x(arrival) - _endWidth(arrival) / 2,
        g.y(arrival.time) + _kEndTimeGap + _arrivalDrop(arrival, badged),
        _endWidth(arrival),
        _arrivalHeight(arrival),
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

  /// The time a street leg takes, [text], in [box]: beside it halfway along.
  Widget _streetTime(String text, Rect box, {required bool isLost}) {
    final style = isLost
        ? _streetTimeStyle.copyWith(color: AppColors.faint)
        : _streetTimeStyle;
    return Positioned(
      left: box.left,
      top: box.top,
      child: IgnorePointer(child: Text(text, style: style)),
    );
  }

  Widget _arrivalLabel(_Geometry g, GraphArrival arrival) {
    final isLost = _isArrivalLost(arrival);
    final color = isLost ? AppColors.faint : AppColors.black;
    return Positioned(
      left: g.x(arrival) - _endWidth(arrival) / 2,
      top:
          g.y(arrival.time) +
          _kEndTimeGap +
          _arrivalDrop(arrival, _badges.keys),
      width: _endWidth(arrival),
      child: Column(
        children: [
          // Where the result ends in a node, the node marks the place.
          if (!arrival.hasStreetLeg)
            Icon(UiIcons.expand, size: _kArrivalArrow, color: color),
          _endTime(
            arrival,
            isLost ? color : _arrivalColor(arrival),
            isLost: isLost,
          ),
        ],
      ),
    );
  }

  /// In the header's colours: red where it is too late, else in the accent
  /// where it is the first of all.
  Color _arrivalColor(GraphArrival arrival) {
    if (arrival.itineraries.any(_isTooLate)) return AppColors.tooLate;
    final isFirst = arrival.itineraries.any(
      (i) => _headers[i].marks.contains(ResultMark.earliest),
    );
    return isFirst ? AppColors.accentOf(context) : AppColors.black;
  }
}

/// A station's name on the graph, for the results in [itineraries].
typedef _StationName = ({
  GraphStation station,
  List<int> itineraries,
  Rect box,
  bool isLost,
});

/// The time zone the axis of [graph] is in: where the first journey starts, so
/// that it says what the clock there does. A journey ending in another one has
/// its own time under it.
String? _axisTzOf(JourneyGraph graph) => graph.itineraries.first.startTz;

/// The zone written with a time at [tz] on the graph: where that clock isn't the
/// phone's, as everywhere, and also where it isn't the axis's. Beside an axis
/// in GMT, the phone's own 14:49 would be read off it as well.
String? _zoneOnGraph(
  DateTime time, {
  required String? tz,
  required String? axisTz,
}) {
  final offset = clockOffset(time, tz: tz);
  return offset == clockOffset(time, tz: axisTz)
      ? zoneSign(time, tz: tz)
      : zoneName(offset);
}

/// Where things go: columns across, time down at the current zoom.
class _Geometry {
  _Geometry(
    this.graph,
    _Columns placed,
    this.scale, {
    required this.topPad,
    required this.turns,
  }) : columns = placed.xs,
       aside = placed.aside;

  final JourneyGraph graph;

  String? get tz => _axisTzOf(graph);

  /// The centre of each result's column.
  final List<double> columns;

  /// See [_JourneyGraphViewState._setAside].
  final Map<GraphSpan, double> aside;
  final GraphScale scale;

  /// From the top of the graph to the first departure.
  final double topPad;

  /// See [_JourneyGraphViewState._turns].
  final Map<GraphRide, double> turns;

  /// The centre of [span]: a ride's bar across every result that takes it,
  /// an end across the results that end there.
  double x(GraphSpan span) =>
      (columns[span.firstColumn] + columns[span.lastColumn]) / 2 +
      (aside[span] ?? 0);
  double y(DateTime time) => topPad + scale.yOf(time);

  /// Where [change] gets off, and on again.
  Offset _offOf(GraphChange change) =>
      Offset(x(change.from), y(change.off.endTime));
  Offset _onOf(GraphChange change) =>
      Offset(x(change.to), y(change.on.startTime));

  /// Where the way of a [change] turns that is off or on a train others stay
  /// on: out of the bar's side, as far as it is named, and down. Null where it
  /// runs from the end of one bar to the start of the next.
  List<Offset>? _cornersOf(GraphChange change) {
    const edge = _kBarWidth / 2;
    final off = _offOf(change), on = _onOf(change);
    if (change.isAtEnd) {
      final side = off.dx - on.dx;
      if (!change.isPartwayOn || side.abs() <= edge) return null;
      final joins = Offset(on.dx + side.sign * edge, on.dy);
      return [off, Offset(off.dx, on.dy), joins];
    }
    final side = graph.sideOf(change);
    final leaves = Offset(off.dx + side * edge, off.dy);
    final turn = turns[change.from]!;
    final isClear = (on.dx - off.dx) * side >= turn;
    if (isClear && !change.isPartwayOn) {
      return [leaves, Offset(on.dx, off.dy), on];
    }
    final x = off.dx + side * turn;
    final isOverBar = (x - on.dx).abs() <= edge - _kBarRadius;
    if (isOverBar && !change.isPartwayOn) {
      return [leaves, Offset(x, off.dy), Offset(x, on.dy)];
    }
    // Into the side of the bar, clear of its round corner and of the name
    // over it.
    final y = on.dy + (change.isPartwayOn ? 0 : _kBarRadius);
    return [
      leaves,
      Offset(x, off.dy),
      Offset(x, y),
      Offset(on.dx + (x - on.dx).sign * edge, y),
    ];
  }

  /// Straight lines through [corners], turning in curves.
  static Path rounded(List<Offset> corners) {
    final path = Path()..moveTo(corners.first.dx, corners.first.dy);
    for (var i = 1; i < corners.length - 1; i++) {
      final at = corners[i];
      final back = corners[i - 1] - at, on = corners[i + 1] - at;
      final radius = [
        _kTurnRadius,
        back.distance / 2,
        on.distance / 2,
      ].reduce(math.min);
      if (radius <= 0) continue;
      final into = at + back / back.distance * radius;
      final out = at + on / on.distance * radius;
      path
        ..lineTo(into.dx, into.dy)
        ..quadraticBezierTo(at.dx, at.dy, out.dx, out.dy);
    }
    return path..lineTo(corners.last.dx, corners.last.dy);
  }

  /// The way from getting off to getting on.
  Path curve(GraphChange change) {
    if (_cornersOf(change) case final corners?) return rounded(corners);
    final from = _offOf(change), to = _onOf(change);
    final bend = (to.dy - from.dy) / 2;
    return Path()
      ..moveTo(from.dx, from.dy)
      ..cubicTo(from.dx, from.dy + bend, to.dx, to.dy - bend, to.dx, to.dy);
  }

  /// Where [curve] is at height [y]: it only ever goes down.
  Offset onCurve(GraphChange change, double y) {
    final from = _offOf(change), to = _onOf(change);
    if (to.dy > from.dy) {
      if (_cornersOf(change) case final corners?) {
        return Offset(corners[1].dx, y);
      }
    }
    return _onBend(from, to, y);
  }

  /// Where the way to the first ride of [departure] is at height [y].
  Offset onWayTo(GraphDeparture departure, double y) => departure.besideRide
      ? Offset(x(departure), y)
      : _onBend(
          Offset(x(departure), this.y(departure.time)),
          Offset(x(departure.ride), this.y(departure.rideTime)),
          y,
        );

  /// Beside the start of the first ride of [departure].
  Offset besideStart(GraphDeparture departure) => Offset(
    x(departure.ride) + _kBarWidth / 2 + _kMarkGap + ChangeMark.size / 2,
    y(departure.rideTime) + ChangeMark.size / 2,
  );

  static Offset _onBend(Offset from, Offset to, double y) {
    if (to.dy <= from.dy) return Offset((from.dx + to.dx) / 2, y);
    var low = 0.0, high = 1.0;
    for (var i = 0; i < 16; i++) {
      final t = (low + high) / 2;
      final down = 1.5 * t * (1 - t) + t * t * t;
      if (from.dy + (to.dy - from.dy) * down < y) {
        low = t;
      } else {
        high = t;
      }
    }
    final across = low * low * (3 - 2 * low);
    return Offset(from.dx + (to.dx - from.dx) * across, y);
  }

  /// Between the bars of a [change] back in time, right beside the first: as
  /// far down as both stand next to each other, and there clear of the name
  /// under the first.
  Offset besideBoth(GraphChange change) {
    const inside = ChangeMark.size / 2;
    final from = _offOf(change), to = _onOf(change);
    final gone = math.min(from.dy, y(change.on.endTime)) - inside;
    final isBeside = gone >= math.max(y(change.off.startTime), to.dy) + inside;
    const near = _kLeastAside / 2;
    return Offset(
      from.dx + ((to.dx - from.dx) / 2).clamp(-near, near),
      isBeside ? gone : from.dy - inside,
    );
  }

  /// Whether the ride [change] gets on is there at height [y].
  bool isOnwardAt(GraphChange change, double y) =>
      y >= this.y(change.on.startTime) && y <= this.y(change.on.endTime);
}

/// Where the columns stand, how wide all of them are, and how far right of
/// their middle what is set aside stands.
typedef _Columns = ({
  List<double> xs,
  double width,
  Map<GraphSpan, double> aside,
});

/// What live data says of a change, for how it is drawn.
enum _ChangeState {
  fine,
  tight,
  missed,

  /// Nobody gets to it any more.
  lost;

  bool get isMarked => this == tight || this == missed;
}

/// How a change is drawn: where its mark stands, or would, and whether it is to
/// a ride that has left by then.
typedef _Link = ({_ChangeState state, Offset mark, bool runsBack});

/// How a ride is drawn: red where it doesn't run, faint where nobody gets to it
/// any more.
typedef _RideLook = ({bool isCancelled, bool isLost});

/// Part of a bar, by the distance from its top.
typedef _Stretch = ({double from, double to});

/// A ride: solid where the selected result is on it, and pale with an edge
/// in its colour where it is not.
class _RideBar extends StatelessWidget {
  const _RideBar({
    required this.ride,
    required this.name,
    required this.color,
    required this.height,
    required this.ridden,
    required this.nameIn,
    required this.look,
    required this.othersLook,
    this.badged = false,
  });

  final GraphRide ride;

  /// How it is drawn where the selected result is on it, or all of it where
  /// that is not; and where only others are.
  final _RideLook look;
  final _RideLook othersLook;

  /// Whether a lock badge sits on its bottom corner, which the time must
  /// stay clear of.
  final bool badged;

  /// Its name, broken into lines that fit.
  final _Name name;
  final Color color;
  final double height;

  /// Where the selected result is on it; null when it is not.
  final _Stretch? ridden;

  /// Where its name goes.
  final _Stretch nameIn;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return Stack(
      clipBehavior: Clip.none,
      children: switch (ridden) {
        null => _pale(scaler),
        (:final from, :final to) when from <= 0 && to >= height => [
          Positioned.fill(child: _fill()),
          _text(look, _onColor, scaler),
        ],
        final ridden => _partlyRidden(ridden, scaler),
      },
    );
  }

  /// From the feed's colours rather than [color], which is moved to stand
  /// out against the background: the text is the one on the ride's badge.
  Color get _onColor =>
      onLineColorOrAccent(ride.leg.routeColor, ride.leg.routeTextColor);

  /// [fill] faint where nobody gets there. Over the page, so the grid does not
  /// run through it.
  static Widget _faint(_RideLook look, Widget fill) => !look.isLost
      ? fill
      : DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(_kBarRadius),
          ),
          child: Opacity(opacity: kLostOpacity, child: fill),
        );

  List<Widget> _pale(TextScaler scaler) {
    // A cancelled ride has no edge to make room for.
    final (out, inside) = look.isCancelled
        ? (0.0, 0.0)
        : (_kEdgeOut, _kEdgeWidth - _kEdgeOut);
    return [
      Positioned.fill(
        left: -out,
        child: _paleFill(look, width: _kBarWidth + out),
      ),
      _text(look, AppColors.black, scaler, left: inside),
    ];
  }

  /// On a train others get on before or off after. The edge stays within
  /// the bar, whose sides are in line all the way down.
  List<Widget> _partlyRidden(_Stretch ridden, TextScaler scaler) {
    final (:from, :to) = ridden;
    final others = <_Stretch>[
      if (from > 0) (from: 0, to: from),
      if (to < height) (from: to, to: height),
    ];
    return [
      for (final stretch in others)
        _part(stretch, _paleFill(othersLook, width: _kBarWidth)),
      _part(ridden, _fill()),
      _text(look, _onColor, scaler),
    ];
  }

  /// What of [bar], as large as the whole of it, lies in [stretch].
  Widget _part(_Stretch stretch, Widget bar) => Positioned.fill(
    child: ClipRect(clipper: _StretchClipper(stretch), child: bar),
  );

  /// A cancelled ride: the wash and the outline it has on the trip's card,
  /// whether the selected result is on it or not. The edge of a pale bar would
  /// make it a train of a red line, as regional ones are.
  static Widget _cancelledFill({bool isPale = false}) {
    final (:ink, :wash) = cancelledRideColors();
    final strength = isPale ? _kPaleCancelled : 1.0;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          wash.withValues(alpha: wash.a * strength),
          AppColors.white,
        ),
        borderRadius: BorderRadius.circular(_kBarRadius),
        border: Border.all(color: ink.withValues(alpha: 0.5 * strength)),
      ),
    );
  }

  Widget _fill() {
    if (look.isCancelled) return _cancelledFill();
    return _faint(
      look,
      DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(_kBarRadius),
        ),
      ),
    );
  }

  /// Mixed into the page rather than see-through, so the grid does not run
  /// through what is written on it.
  Widget _paleFill(_RideLook look, {required double width}) {
    if (look.isCancelled) return _cancelledFill(isPale: true);
    return _faint(
      look,
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              color,
              color,
              Color.lerp(AppColors.white, color, _kPaleOpacity)!,
            ],
            stops: [0, _kEdgeWidth / width, _kEdgeWidth / width],
          ),
          borderRadius: BorderRadius.circular(_kBarRadius),
        ),
      ),
    );
  }

  /// The name, and how long the ride takes when [nameIn] has space for it.
  Widget _text(
    _RideLook look,
    Color onFill,
    TextScaler scaler, {
    double left = 0,
  }) {
    // Out of reach, it still says which train that is, as the itinerary does.
    final color = look.isCancelled
        ? cancelledRideColors().ink
        : look.isLost
        ? AppColors.faint
        : onFill;
    TextStyle named(TextStyle style) => look.isCancelled
        ? style.copyWith(
            decoration: TextDecoration.lineThrough,
            decorationColor: color,
            decorationThickness: 1.6,
          )
        : style;
    final hasBadge = badged && nameIn.to >= height;
    final timed =
        nameIn.to - nameIn.from >=
        heightFor(name, scaler) +
            name.time.length * scaler.scale(TextFormats.tiny.fontSize!) * 1.15 +
            (hasBadge ? _LockBadge.inside : 0);
    return Positioned(
      left: left,
      right: 0,
      top: nameIn.from,
      height: math.max(0, nameIn.to - nameIn.from),
      child: Container(
        padding: const EdgeInsets.only(top: _textTop),
        alignment: Alignment.topCenter,
        clipBehavior: Clip.hardEdge,
        decoration: const BoxDecoration(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final line in name.main) _line(line, named(nameStyle(color))),
            for (final line in name.note) _line(line, named(noteStyle(color))),
            if (timed)
              for (final line in name.time) _line(line, timeStyle(color)),
          ],
        ),
      ),
    );
  }

  static Widget _line(String text, TextStyle style) => Text(
    text,
    maxLines: 1,
    softWrap: false,
    textAlign: TextAlign.center,
    style: style,
  );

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

class _StretchClipper extends CustomClipper<Rect> {
  const _StretchClipper(this.stretch);

  final _Stretch stretch;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, stretch.from, size.width, stretch.to);

  @override
  bool shouldReclip(_StretchClipper old) => old.stretch != stretch;
}

/// What a ride's bar says, each in lines that fit: its name, what the name
/// had in brackets, and how long the ride takes.
typedef _Name = ({List<String> main, List<String> note, List<String> time});

class _StationMarker extends StatelessWidget {
  const _StationMarker({
    required this.station,
    required this.locked,
    required this.accent,
    this.isLost = false,
    this.onTap,
  });

  final GraphStation station;

  /// Nobody gets there any more.
  final bool isLost;
  final bool locked;
  final Color accent;
  final VoidCallback? onTap;

  /// How tall a label is at the usual text size.
  static const double labelHeight = 15;

  /// How tall it is at the rider's.
  static double heightIn(TextScaler scaler) {
    final text = TextFormats.tiny.fontSize!;
    return labelHeight * math.max(1, scaler.scale(text) / text);
  }

  /// Width a label takes beyond its text: padding, and the lock icon a
  /// locked station shows.
  static double chrome({required bool locked}) => 6 + (locked ? 11 : 0);

  static TextStyle textStyle(Color color) =>
      TextFormats.tiny.copyWith(color: color);

  @override
  Widget build(BuildContext context) {
    final ink = locked
        ? accent
        : isLost
        ? AppColors.faint
        : AppColors.black;
    final label = Container(
      height: heightIn(MediaQuery.textScalerOf(context)),
      padding: const EdgeInsets.symmetric(horizontal: 3),
      decoration: _plate,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (locked) ...[
            Icon(UiIcons.heldRide, size: 9, color: ink),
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
      child: Center(child: label),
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
    required this.links,
    required this.settingOff,
    required this.lostEnds,
    this.lateFrom,
  });

  final Map<GraphChange, _Link> links;

  /// The ways to a first ride that are missed or tight.
  final Map<GraphDeparture, _Link> settingOff;

  /// The ends nobody gets to any more.
  final Set<GraphEnd> lostEnds;

  final _Geometry g;

  /// The time asked for, where there are results past it.
  final DateTime? lateFrom;

  final DateTime now;
  final Color accent;
  final int selected;

  /// As thin as the grid, and solid: dashes are a walk.
  static Paint get _lateRule => Paint()
    ..color = AppColors.tooLate
    ..strokeWidth = 1;

  @override
  void paint(Canvas canvas, Size size) {
    _paintHours(canvas, size);
    if (lateFrom case final time?) {
      final y = g.y(time);
      canvas.drawLine(
        Offset(_kAxisWidth - _kTickLength, y),
        Offset(size.width, y),
        _lateRule,
      );
    }
    _paintNow(canvas, size);
    links.forEach((change, link) => _paintChange(canvas, change, link));
    for (final end in [...g.graph.departures, ...g.graph.arrivals]) {
      _paintStreetLeg(canvas, end);
    }
  }

  /// A spline from getting off to getting on; level where that is back in time.
  /// It has the colour of what is wrong up to the mark, and past one that is
  /// missed it is what nobody goes any more.
  void _paintChange(Canvas canvas, GraphChange change, _Link link) {
    final (:state, :mark, :runsBack) = link;
    final onSelected = change.itineraries.contains(selected);
    Paint pen(Color color, {bool isLost = false}) => Paint()
      ..color = onSelected && !isLost
          ? color
          : color.withValues(alpha: _kUnselectedOpacity)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    void draw(Path path, Paint paint) =>
        canvas.drawPath(change.changesStation ? _dashed(path) : path, paint);

    final before = switch (state) {
      _ChangeState.fine => pen(_kChangeColor),
      _ChangeState.tight => pen(AppColors.alertIcon),
      _ChangeState.missed => pen(AppColors.destructive),
      _ChangeState.lost => pen(_kChangeColor, isLost: true),
    };
    final after = state == _ChangeState.missed
        ? pen(_kChangeColor, isLost: true)
        : before;
    if (runsBack) {
      Path level(double from, double to) => Path()
        ..moveTo(from, mark.dy)
        ..lineTo(to, mark.dy);
      draw(level(g.x(change.from), mark.dx), before);
      if (g.isOnwardAt(change, mark.dy)) {
        draw(level(mark.dx, g.x(change.to)), after);
      }
      return;
    }
    final path = g.curve(change);
    if (state != _ChangeState.missed) return draw(path, before);
    _paintBroken(canvas, path, mark.dy, draw, before: before, after: after);
  }

  /// [path] in one pen down to [at], and in another from there.
  static void _paintBroken(
    Canvas canvas,
    Path path,
    double at,
    void Function(Path path, Paint paint) draw, {
    required Paint before,
    required Paint after,
  }) {
    final around = path.getBounds().inflate(4);
    for (final (from, to, paint) in [
      (around.top, at, before),
      (at, around.bottom, after),
    ]) {
      canvas
        ..save()
        ..clipRect(Rect.fromLTRB(around.left, from, around.right, to));
      draw(path, paint);
      canvas.restore();
    }
  }

  /// The way to the first ride or from the last, as a dashed spline from
  /// the ride to the time the result leaves or arrives.
  void _paintStreetLeg(Canvas canvas, GraphEnd end) {
    if (!end.hasStreetLeg) {
      if (end.besideRide) _paintBeside(canvas, end);
      return;
    }
    final at = Offset(g.x(end), g.y(end.time));
    final ride = Offset(g.x(end.ride), g.y(end.rideTime));
    final bend = (ride.dy - at.dy) / 2;
    final side = (at.dx - ride.dx).sign * _kBarWidth / 2;
    final path = end.besideRide
        ? _Geometry.rounded([
            at,
            Offset(at.dx, ride.dy),
            ride.translate(side, 0),
          ])
        : (Path()
            ..moveTo(at.dx, at.dy)
            ..cubicTo(
              at.dx,
              at.dy + bend,
              ride.dx,
              ride.dy - bend,
              ride.dx,
              ride.dy,
            ));
    final onSelected =
        end.itineraries.contains(selected) && !lostEnds.contains(end);
    Paint pen(Color color, {bool isLost = false}) => Paint()
      ..color = onSelected && !isLost
          ? color
          : color.withValues(alpha: _kUnselectedOpacity)
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    void draw(Path path, Paint paint) =>
        canvas.drawPath(_dashed(path, dash: 6, gap: 4), paint);
    switch (settingOff[end]) {
      case (state: _ChangeState.missed, :final mark, runsBack: _):
        _paintBroken(
          canvas,
          path,
          mark.dy,
          draw,
          before: pen(AppColors.destructive),
          after: pen(kStreetLegColor, isLost: true),
        );
      case (state: _, mark: _, runsBack: _):
        draw(path, pen(AppColors.alertIcon));
      case null:
        draw(path, pen(kStreetLegColor));
    }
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
        ..color = end.itineraries.contains(selected) && !lostEnds.contains(end)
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
      canvas.drawLine(
        Offset(_kAxisWidth - _kTickLength, y),
        Offset(size.width, y),
        line,
      );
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
      !mapEquals(old.g.aside, g.aside) ||
      !mapEquals(old.links, links) ||
      !mapEquals(old.settingOff, settingOff) ||
      !setEquals(old.lostEnds, lostEnds) ||
      old.now != now ||
      old.accent != accent ||
      old.lateFrom != lateFrom ||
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
  final tz = g.tz;
  final start = clockAt(g.graph.start, tz: tz);
  final day = dayAt(g.graph.start, tz: tz);
  final sinceMidnight = start.difference(day).inMinutes;
  DateTime? last;
  // By what the clock shows, so that they stay on full hours over a night the
  // clocks change.
  for (var at = (sinceMidnight ~/ step + 1) * step; ; at += step) {
    final tick = momentOf(day, minute: at, tz: tz);
    if (!tick.isBefore(g.graph.end)) return;
    // An hour that is skipped is the one after it.
    if (last != null && !tick.isAfter(last)) continue;
    yield last = tick;
  }
}

/// The time labels, the axis rule and the "now" dot, drawn in the pinned
/// strip left of the columns and shifted with the vertical [scroll].
class _AxisPainter extends CustomPainter {
  _AxisPainter(
    this.g,
    this.textStyle, {
    required this.scroll,
    required this.covered,
    required this.now,
    required this.accent,
    this.lateFrom,
    this.lateTz,
  }) : super(repaint: scroll);

  final _Geometry g;

  /// See [_GraphPainter.lateFrom], and the time zone it was asked for in.
  final DateTime? lateFrom;
  final String? lateTz;

  /// The ambient text style, for its font: a painter inherits none.
  final TextStyle textStyle;
  final ScrollController scroll;

  /// How much of the graph's top the strip starts below.
  final double covered;
  final DateTime now;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = AppColors.white);
    canvas.translate(0, -covered - (scroll.hasClients ? scroll.offset : 0));
    _paintLabels(canvas);
    _paintRule(canvas);
    if (_isUnderway(g, now)) {
      canvas.drawCircle(
        Offset(_kAxisWidth - 2, g.y(now)),
        4,
        Paint()..color = accent,
      );
    }
    _paintZone(canvas, size);
  }

  /// The zone the axis is in, where that isn't the phone's: over its top, and
  /// there however far down it is scrolled.
  void _paintZone(Canvas canvas, Size size) {
    final top = covered + (scroll.hasClients ? scroll.offset : 0);
    final zone = zoneSign(g.scale.timeAt(top - g.topPad), tz: g.tz);
    if (zone == null) return;
    final label = _zoneLabel(zone);
    canvas.drawRect(
      Rect.fromLTWH(0, top, _kAxisWidth - _kTickLength, label.height + 2),
      Paint()..color = AppColors.white,
    );
    _writeZone(canvas, label, top + 2);
  }

  /// [zone] as the axis writes it: over two lines where it is too long for one,
  /// as "GMT+5:30" is.
  TextPainter _zoneLabel(String zone) {
    TextPainter label(String text) => TextPainter(
      text: TextSpan(text: text, style: textStyle.merge(zoneSignStyle())),
      textAlign: TextAlign.right,
      textDirection: TextDirection.ltr,
    )..layout();
    final whole = label(zone);
    if (whole.width <= _kAxisWidth - _kTickLength - 2) return whole;
    whole.dispose();
    return label(zone.replaceFirst('GMT', 'GMT\n'));
  }

  void _writeZone(Canvas canvas, TextPainter label, double top) {
    // Under the labels' end, or from the edge where it is longer than that.
    final left = math.max(0.0, _kAxisWidth - _kLabelInset - label.width);
    label.paint(canvas, Offset(left, top));
    label.dispose();
  }

  /// The zone said with [lateFrom], if any.
  String? get _lateZone => switch (lateFrom) {
    final time? => _zoneOnGraph(time, tz: lateTz, axisTz: g.tz),
    null => null,
  };
  double get _lateZoneRoom => switch (_lateZone) {
    final zone? => _zoneLabel(zone).height,
    null => 0,
  };

  void _paintLabels(Canvas canvas) {
    final line = Paint()
      ..color = AppColors.hairline
      ..strokeWidth = 1;
    var labelledTo = double.negativeInfinity;
    final lateY = switch (lateFrom) {
      final time? => _paintLate(canvas, time),
      null => null,
    };
    for (final tick in _ticks(g)) {
      final y = g.y(tick);
      canvas.drawLine(
        Offset(_kAxisWidth - _kTickLength, y),
        Offset(_kAxisWidth, y),
        line,
      );
      // A stretch can push two ticks together; skip a label that would
      // overlap the one above.
      final clock = clockAt(tick, tz: g.tz);
      final isMidnight = clock.hour == 0 && clock.minute == 0;
      final halfHeight = _kMinLabelGap / (isMidnight ? 2 : 4);
      if (y - halfHeight < labelledTo) continue;
      // The time asked for matters more than a full hour beside it.
      final reach = halfHeight + (_kMinLabelGap + _lateZoneRoom) / 2;
      if (lateY != null && (y - lateY).abs() < reach) continue;
      final label = TextPainter(
        text: TextSpan(
          // Where a day starts, which: the times under it are on that one.
          text: isMidnight
              ? '${formatWeekday(clock)}\n${formatDayMonth(clock)}'
              : clockDigits(tick, tz: g.tz),
          style: textStyle
              .merge(TextFormats.tiny)
              .copyWith(color: AppColors.black),
        ),
        textAlign: TextAlign.right,
        textDirection: TextDirection.ltr,
      )..layout();
      final top = isMidnight ? y - label.height / 2 : y - 6;
      label.paint(
        canvas,
        Offset(_kAxisWidth - _kLabelInset - label.width, top),
      );
      labelledTo = y + halfHeight;
    }
  }

  /// The end of the line of the time asked for: its icon and [time], in its
  /// red, and its zone where that isn't the axis's. Returns where it is.
  double _paintLate(Canvas canvas, DateTime time) {
    final y = g.y(time);
    final icon = UiIcons.tooLate;
    final color = AppColors.tooLate;
    final label = TextPainter(
      text: TextSpan(
        children: [
          TextSpan(
            text: '${String.fromCharCode(icon.codePoint)}\n',
            style: TextFormats.caption.copyWith(
              fontFamily: icon.fontFamily,
              package: icon.fontPackage,
              height: 1.2,
              color: color,
            ),
          ),
          TextSpan(
            text: clockDigits(time, tz: lateTz),
            style: textStyle.merge(TextFormats.tiny).copyWith(color: color),
          ),
        ],
      ),
      textAlign: TextAlign.right,
      textDirection: TextDirection.ltr,
    )..layout();
    final top = y - (label.height + _lateZoneRoom) / 2;
    label.paint(canvas, Offset(_kAxisWidth - _kLabelInset - label.width, top));
    if (_lateZone case final zone?) {
      _writeZone(canvas, _zoneLabel(zone), top + label.height);
    }
    canvas.drawLine(
      Offset(_kAxisWidth - _kTickLength, y),
      Offset(_kAxisWidth, y),
      _GraphPainter._lateRule,
    );
    return y;
  }

  /// Solid where time is to scale and dotted where it was stretched to fit
  /// labels.
  void _paintRule(Canvas canvas) {
    final axis = Paint()
      ..color = AppColors.black.withValues(alpha: 0.3)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    const x = _kAxisWidth - 2;
    var y = g.topPad;
    final bottom = g.topPad + g.scale.height;
    for (final (from, to) in g.scale.stretchedSpans) {
      canvas.drawLine(Offset(x, y), Offset(x, g.topPad + from), axis);
      canvas.drawPath(
        _GraphPainter._dashed(
          Path()
            ..moveTo(x, g.topPad + from)
            ..lineTo(x, g.topPad + to),
          dash: 1.5,
          gap: 3,
        ),
        axis,
      );
      y = g.topPad + to;
    }
    canvas.drawLine(Offset(x, y), Offset(x, bottom), axis);
  }

  @override
  bool shouldRepaint(_AxisPainter old) =>
      old.g.graph != g.graph ||
      old.g.scale != g.scale ||
      old.now != now ||
      old.accent != accent ||
      old.lateFrom != lateFrom ||
      old.lateTz != lateTz ||
      old.covered != covered ||
      old.scroll != scroll;
}
