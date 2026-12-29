import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../models/itinerary.dart';
import '../../models/saved_trip.dart';
import '../../theme/app_colors.dart';
import '../../theme/text_formats.dart';
import '../../theme/ui_icons.dart';
import '../../utils/leg_helper.dart';
import '../../utils/plan_names.dart';
import '../../utils/plan_tab_widths.dart';
import '../../utils/time_utils.dart';
import '../time_text.dart';
import 'line/line_taps.dart' show kLineTarget;
import 'line/plan_sign.dart';

/// One of a trip's ways as its tab has it: a plan, or a way nobody saved.
@immutable
class PlanTab {
  const PlanTab({
    required this.plan,
    required this.name,
    required this.journey,
    this.look = PlanSignLook.open,
    this.isOff = false,
  });

  /// Null for a way that is no plan yet.
  final SavedTrip? plan;
  final PlanName name;

  /// As it runs now, for when it leaves and gets there.
  final Itinerary journey;
  final PlanSignLook look;

  /// Nobody gets there with it any more.
  final bool isOff;
}

/// The plans of a trip, each by its letter, its name and its times, under the
/// itinerary's bar: which this is, and the others a tap away. Holding any of
/// them, the open one too, asks for its actions. A way put together from
/// several, which nobody saved, has a dashed tab with the bookmark, and a tap
/// saves it.
///
/// What doesn't fit beside each other scrolls, the open one in view.
class PlanTabs extends StatefulWidget {
  const PlanTabs({
    super.key,
    required this.tabs,
    required this.open,
    required this.onOpen,
    required this.onHold,
    required this.onSave,
  });

  final List<PlanTab> tabs;

  /// Which of them is on screen.
  final int open;

  /// A tap on a plan other than the open one.
  final ValueChanged<SavedTrip> onOpen;

  /// Any plan held, called while the finger is still down.
  final ValueChanged<SavedTrip> onHold;

  /// Saves the way on screen, which is no plan yet.
  final VoidCallback onSave;

  /// Around the row of tabs.
  static const double _padding = 4;

  /// The least of another tab that still shows it is there.
  static const double _leastOfAnother = 20;

  /// Whether [width] has the open tab in full and enough of another to see that
  /// there is one.
  bool showOthersIn(BuildContext context, double width) {
    final room = width - 2 * _padding;
    final widths = _PlanTabsState._widthsIn(context, tabs, room);
    return widths.fold(0.0, (sum, width) => sum + width) <= room + 0.5 ||
        widths[open] + _leastOfAnother <= room;
  }

  @override
  State<PlanTabs> createState() => _PlanTabsState();
}

class _PlanTabsState extends State<PlanTabs> {
  ScrollController _scroll = ScrollController();
  List<double> _widths = const [];

  /// The width the tabs were last laid out in.
  double? _room;

  static const double _signGap = 6;
  static const double _iconSize = 14;
  static const double _iconGap = 3;

  /// How much of the tab before the open one stays in view, where the open one
  /// leaves that.
  static const double _peek = 34;

  /// Rounding, and the open tab's edge.
  static const double _slack = 4;

  static const TextStyle _nameFormat = TextFormats.footnoteMedium;
  static const TextStyle _timeFormat = TextFormats.caption;

  @override
  void didUpdateWidget(PlanTabs old) {
    super.didUpdateWidget(old);
    if (old.open != widget.open || old.tabs.length != widget.tabs.length) {
      _showOpen();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _showOpen() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || !_scroll.hasClients) return;
    _scroll.jumpTo(_offsetOfOpen);
  });

  /// Where the open tab is in view in full, with some of the one before it.
  double get _offsetOfOpen {
    final room = _room;
    if (room == null) return 0;
    final before = _widths.take(widget.open).fold(0.0, (sum, w) => sum + w);
    final all = _widths.fold(0.0, (sum, w) => sum + w);
    final spare = math.max(0.0, room - _widths[widget.open]);
    return (before - math.min(_peek, spare)).clamp(
      0,
      math.max(0.0, all - room),
    );
  }

  /// Lays the tabs out in [room]. In another width than before they start anew
  /// with the open one in view: beside the itinerary's buttons there is less.
  void _layOutIn(BuildContext context, double room) {
    _widths = _widthsIn(context, widget.tabs, room);
    if (room == _room) return;
    _room = room;
    final old = _scroll;
    _scroll = ScrollController(initialScrollOffset: _offsetOfOpen);
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  static List<double> _widthsIn(
    BuildContext context,
    List<PlanTab> tabs,
    double room,
  ) => planTabWidths([
    for (final tab in tabs) _contentWidth(context, tab),
  ], room);

  static String _times(PlanTab tab) => '${_leaves(tab)}–${_arrives(tab)}';
  static String _leaves(PlanTab tab) =>
      formatTime(tab.journey.startTime, tz: tab.journey.startTz);
  static String _arrives(PlanTab tab) =>
      formatTime(tab.journey.endTime, tz: tab.journey.endTz);

  static double _measure(BuildContext context, String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  /// What a tab needs for its name and times in full.
  static double _contentWidth(BuildContext context, PlanTab tab) =>
      math.max(
        _measure(context, tab.name.text, _nameFormat) +
            (tab.name.unclearRide == null ? 0 : _iconSize + _iconGap),
        _measure(context, _times(tab), _timeFormat),
      ) +
      PlanSign.width +
      _signGap +
      _slack;

  @override
  Widget build(BuildContext context) {
    final height = [
      _nameFormat,
      _timeFormat,
    ].fold(_tabMargin, (sum, format) => sum + _lineHeight(context, format));
    return Container(
      padding: const EdgeInsets.all(PlanTabs._padding),
      decoration: BoxDecoration(
        color: AppColors.black.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          _layOutIn(context, constraints.maxWidth);
          return ClipRRect(
            borderRadius: BorderRadius.circular(_OpenTabPainter.radius),
            child: SingleChildScrollView(
              key: ValueKey(_room),
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (i, tab) in widget.tabs.indexed)
                    SizedBox(
                      width: _widths[i],
                      height: math.max(kLineTarget, height),
                      child: _tab(tab, isOpen: i == widget.open),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  static const double _tabMargin = 14;
  static const double _lineSpacing = 1.2;

  static double _lineHeight(BuildContext context, TextStyle format) =>
      MediaQuery.textScalerOf(context).scale(format.fontSize!) * _lineSpacing;

  Widget _tab(PlanTab tab, {required bool isOpen}) {
    final plan = tab.plan;
    // A way nobody has saved carries the bookmark, and that saves it.
    final onTap = plan == null
        ? widget.onSave
        : isOpen
        ? null
        : () => widget.onOpen(plan);
    return Semantics(
      button: onTap != null,
      selected: isOpen,
      onTapHint: plan == null ? 'save it as another plan' : null,
      label: _spoken(tab),
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: onTap,
        onLongPress: plan == null ? null : () => widget.onHold(plan),
        child: CustomPaint(
          painter: isOpen
              ? _OpenTabPainter(
                  AppColors.accentOf(context),
                  isDashed: plan == null,
                )
              : null,
          child: _content(tab, isOpen: isOpen),
        ),
      ),
    );
  }

  static String _spoken(PlanTab tab) {
    final ride = tab.name.unclearRide;
    final letter = tab.plan?.letter;
    return [
      if (letter == null) 'Not saved' else 'Plan $letter',
      if (ride != null)
        '${getTransitModeName(ride.mode)} ${tab.name.text}'
      else
        tab.name.text,
      '${_leaves(tab)} to ${_arrives(tab)}',
      if (tab.isOff) 'out of reach',
    ].join(', ');
  }

  static const double _lostAlpha = 0.45;
  static const double _nameAlpha = 0.72;
  static const double _timeAlpha = 0.6;

  Widget _content(PlanTab tab, {required bool isOpen}) {
    // The open one stays readable: it is what is on screen.
    final isGone = tab.isOff && !isOpen;
    Color ink(double alpha) =>
        AppColors.black.withValues(alpha: isGone ? _lostAlpha : alpha);
    final nameInk = ink(isOpen ? 1 : _nameAlpha);
    final timeInk = ink(isOpen ? _nameAlpha : _timeAlpha);
    final lost = AppColors.black.withValues(alpha: _lostAlpha);
    final ride = tab.name.unclearRide;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(
          width: PlanSign.width,
          child: Center(child: _signOf(tab)),
        ),
        const SizedBox(width: _signGap),
        Flexible(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (ride != null) ...[
                    Icon(legIcon(ride), size: _iconSize, color: nameInk),
                    const SizedBox(width: _iconGap),
                  ],
                  Flexible(
                    child: Text(
                      tab.name.text,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.fade,
                      style: _nameFormat.copyWith(color: nameInk),
                    ),
                  ),
                ],
              ),
              Text.rich(
                TextSpan(
                  children: [
                    timeSpan(tab.journey.startTime, tz: tab.journey.startTz),
                    const TextSpan(text: '–'),
                    timeSpan(
                      tab.journey.endTime,
                      tz: tab.journey.endTz,
                      style: tab.isOff
                          ? TextStyle(
                              color: lost,
                              decoration: TextDecoration.lineThrough,
                              decorationColor: lost,
                            )
                          : null,
                    ),
                  ],
                ),
                maxLines: 1,
                softWrap: false,
                style: _timeFormat.copyWith(color: timeInk),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static const double _bookmark = 16;

  Widget _signOf(PlanTab tab) => switch (tab.plan?.letter) {
    final letter? => PlanSign(letter, look: tab.look),
    null => Icon(
      UiIcons.savedTrips,
      size: _bookmark,
      color: AppColors.accentOf(context),
    ),
  };
}

/// The open tab's plate; dashed for a way nobody has saved.
class _OpenTabPainter extends CustomPainter {
  const _OpenTabPainter(this.accent, {required this.isDashed});
  final Color accent;
  final bool isDashed;

  static const double radius = 10;
  static const double _stroke = 1.5;
  static const double _dash = 5;
  static const double _gap = 3.5;

  @override
  void paint(Canvas canvas, Size size) {
    final plate = RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(_stroke / 2),
      const Radius.circular(radius),
    );
    canvas.drawRRect(plate, Paint()..color = AppColors.white);
    final edge = Path()..addRRect(plate);
    final pen = Paint()
      ..color = accent
      ..strokeWidth = _stroke
      ..style = PaintingStyle.stroke;
    if (!isDashed) {
      canvas.drawPath(edge, pen);
      return;
    }
    for (final metric in edge.computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += _dash + _gap) {
        canvas.drawPath(metric.extractPath(at, at + _dash), pen);
      }
    }
  }

  @override
  bool shouldRepaint(_OpenTabPainter old) =>
      old.accent != accent || old.isDashed != isDashed;
}
