import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../models/itinerary.dart';
import '../../models/saved_trip.dart';
import '../../theme/app_colors.dart';
import '../../theme/journey_metrics.dart';
import '../../utils/color_utils.dart';
import '../../utils/journey_colors.dart';
import '../../utils/plan_segments.dart';
import '../../utils/time_utils.dart';
import '../plan_letter_tag.dart';
import '../route_badge_pill.dart';

/// The rail's centre, from the row's left edge: where every spine row draws
/// it, and where a branch leaves it.
double spineCentreOf(BuildContext context) =>
    JourneyMetrics.screenPadding +
    JourneyMetrics.timeColumnOf(context) +
    JourneyMetrics.gutter / 2;

/// How far right of the rail a branch card starts; the curve spans it.
const double _kBranchReach = 28;

/// The plans of a trip, one segment each, under the detail's title: which
/// plan this is, and each plan's actions a tap away, the open one's too.
/// Segments go by letter, Plan A
/// first, so each plan keeps its place whichever is open. Where not all fit
/// with their times, the last ones show only their letter; where not even
/// the letters fit, the row swipes sideways, like a browser's tabs.
class PlanSwitcher extends StatelessWidget {
  const PlanSwitcher({
    super.key,
    required this.plans,
    required this.selectedId,
    required this.onTap,
  });

  final List<SavedTrip> plans;
  final String selectedId;
  final ValueChanged<SavedTrip> onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.black.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final fullWidth = _Segment.fullWidth(context, plans);
          final withTimes = plansWithTimes(
            count: plans.length,
            selected: plans.indexWhere((plan) => plan.id == selectedId),
            width: width,
            fullWidth: fullWidth,
            letterWidth: _Segment.letterWidth,
          );
          final openWidth = scrollingOpenWidth(
            count: plans.length,
            width: width,
            fullWidth: fullWidth,
            letterWidth: _Segment.letterWidth,
          );
          if (openWidth != null) {
            return _ScrollingPlans(
              // Opens with the open plan in view, whichever that becomes.
              key: ValueKey(selectedId),
              width: width,
              openWidth: openWidth,
              open: withTimes.indexOf(true),
              children: [
                for (final (i, plan) in plans.indexed)
                  _segment(plan, accent, showTimes: withTimes[i]),
              ],
            );
          }
          return Row(
            children: [
              for (final (i, plan) in plans.indexed)
                if (withTimes[i])
                  Expanded(child: _segment(plan, accent, showTimes: true))
                else
                  SizedBox(
                    width: _Segment.letterWidth,
                    child: _segment(plan, accent, showTimes: false),
                  ),
            ],
          );
        },
      ),
    );
  }

  Widget _segment(SavedTrip plan, Color accent, {required bool showTimes}) =>
      _Segment(
        plan: plan,
        selected: plan.id == selectedId,
        showTimes: showTimes,
        accent: accent,
        onTap: () => onTap(plan),
      );
}

/// The switcher's plans in a row wider than it: the [open] one
/// [openWidth] wide, the others only letters. It starts with the open plan
/// in view, and fades out at each edge there is more beyond.
class _ScrollingPlans extends StatefulWidget {
  const _ScrollingPlans({
    super.key,
    required this.width,
    required this.openWidth,
    required this.open,
    required this.children,
  });

  final double width;
  final double openWidth;
  final int open;
  final List<Widget> children;

  @override
  State<_ScrollingPlans> createState() => _ScrollingPlansState();
}

class _ScrollingPlansState extends State<_ScrollingPlans> {
  /// How far in from an edge the fade reaches, once scrolled that far.
  static const double _fade = 20;

  late final _controller = ScrollController(initialScrollOffset: _centred);

  double get _hidden =>
      widget.openWidth +
      (widget.children.length - 1) * _Segment.letterWidth -
      widget.width;

  /// The offset with the open plan in the middle, or as near as the ends
  /// of the row let it be.
  double get _centred {
    final before = widget.open * _Segment.letterWidth;
    final centred = before - (widget.width - widget.openWidth) / 2;
    return centred.clamp(0.0, math.max(0.0, _hidden));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Shader _fadeEdges(Rect bounds) {
    final offset = _controller.hasClients ? _controller.offset : _centred;
    double reach(double beyond) =>
        beyond.clamp(0.0, _fade) / math.max(1, bounds.width);
    const shown = AppColors.solidBlack;
    final gone = shown.withValues(alpha: 0);
    return LinearGradient(
      colors: [gone, shown, shown, gone],
      stops: [0, reach(offset), 1 - reach(_hidden - offset), 1],
    ).createShader(bounds);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, child) => ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: _fadeEdges,
        child: child,
      ),
      child: SingleChildScrollView(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (i, child) in widget.children.indexed)
              SizedBox(
                width: i == widget.open
                    ? widget.openWidth
                    : _Segment.letterWidth,
                child: child,
              ),
          ],
        ),
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.plan,
    required this.selected,
    required this.showTimes,
    required this.accent,
    required this.onTap,
  });

  final SavedTrip plan;
  final bool selected;

  /// Off where there is no room for them: only the letter shows.
  final bool showTimes;
  final Color accent;
  final VoidCallback onTap;

  /// A segment showing only its letter: the tile, and a gap to the next.
  static const double letterWidth = 44;

  static const double _tagSize = 18;
  static const double _tagGap = 6;

  /// Kept clear between one segment's content and the next one's.
  static const double _clearance = 4;

  static const TextStyle _selectedStyle = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w700,
  );

  static String _times(SavedTrip plan) =>
      '${formatTime(plan.departureTime)}–${formatTime(plan.arrivalTime)}';

  /// What any of [plans] needs to show its times at the reader's text size.
  /// Measured as if selected, the widest it gets, so opening another plan
  /// doesn't change what fits.
  static double fullWidth(BuildContext context, List<SavedTrip> plans) {
    final style = DefaultTextStyle.of(context).style.merge(_selectedStyle);
    final scaler = MediaQuery.textScalerOf(context);
    var widest = 0.0;
    for (final plan in plans) {
      final painter = TextPainter(
        text: TextSpan(text: _times(plan), style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return (_tagSize + _tagGap + widest + _clearance).ceilToDouble();
  }

  @override
  Widget build(BuildContext context) {
    final times = _times(plan);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Semantics(
        button: true,
        selected: selected,
        label: 'Plan ${plan.letter}, $times',
        excludeSemantics: true,
        child: SizedBox(
          height: PlanLetterTag.tileSize,
          child: showTimes
              ? _writtenOut(times)
              : Center(child: PlanLetterTag.tile(letter: plan.letter ?? '')),
        ),
      ),
    );
  }

  Widget _writtenOut(String times) => Container(
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: selected ? AppColors.white : null,
      borderRadius: BorderRadius.circular(PlanLetterTag.tileRadius),
      border: selected ? Border.all(color: accent, width: 1.5) : null,
    ),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PlanLetterTag(letter: plan.letter ?? '', size: _tagSize),
          const SizedBox(width: _tagGap),
          Text(
            times,
            style: _selectedStyle.copyWith(
              fontWeight: selected ? null : FontWeight.w500,
              color: AppColors.black.withValues(alpha: selected ? 1 : 0.6),
            ),
          ),
        ],
      ),
    ),
  );
}

/// What the plan on screen is for, said once under the switcher.
class PlanRoleLine extends StatelessWidget {
  const PlanRoleLine({super.key, required this.letter, required this.role});

  final String letter;
  final String role;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        children: [
          PlanLetterTag(letter: letter, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              role,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.black.withValues(alpha: 0.7),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Over the legs a plan shares with Plan A: they stay in full, since on the
/// day they are the legs being ridden.
class SharedWithPlanLabel extends StatelessWidget {
  const SharedWithPlanLabel({
    super.key,
    required this.letter,
    required this.until,
  });

  final String letter;
  final String until;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
      child: Row(
        children: [
          PlanLetterTag(letter: letter, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Same as Plan $letter until $until',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.black.withValues(alpha: 0.55),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Another plan of the trip, where it leaves the timeline: a card on a grey
/// dashed branch that curves off the rail into it. With [rejoins], where it
/// comes back: the branch curves out of the card into the rail below.
/// Tapping it opens that plan.
class PlanBranchCard extends StatelessWidget {
  const PlanBranchCard({
    super.key,
    required this.letter,
    required this.title,
    required this.ride,
    required this.detail,
    required this.onTap,
    this.lost = false,
    this.rejoins = false,
  });

  final String letter;

  /// The other plan comes back on to this one's way here, rather than
  /// leaving it.
  final bool rejoins;

  /// The plan no longer works, on the day: drawn faded, [detail] saying
  /// why. It still opens, to see what it was.
  final bool lost;

  /// "Plan C, if you miss this change", "Plan B rejoins here".
  final String title;

  /// The other plan's ride boarded here.
  final Leg? ride;

  /// "09:55 · arr 11:26".
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final spineCentre = spineCentreOf(context);
    final tag = Opacity(
      opacity: lost ? 0.5 : 1,
      child: PlanLetterTag(letter: letter, size: 22),
    );
    Widget chevron(IconData icon) => Icon(
      icon,
      size: 18,
      color: lost ? AppColors.black.withValues(alpha: 0.3) : accent,
    );
    return CustomPaint(
      painter: _BranchPainter(spineCentre: spineCentre, rejoins: rejoins),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          spineCentre + _kBranchReach,
          2,
          JourneyMetrics.screenPadding,
          8,
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Semantics(
            button: true,
            label: '$title, $detail',
            excludeSemantics: true,
            child: Container(
              padding: rejoins
                  ? const EdgeInsets.fromLTRB(8, 8, 10, 8)
                  : const EdgeInsets.fromLTRB(10, 8, 8, 8),
              decoration: BoxDecoration(
                color: AppColors.black.withValues(alpha: 0.035),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.hairline),
              ),
              child: Row(
                // A plan coming back reads the other way, as its branch
                // runs: the chevron first, pointing at the text, and the
                // plan's letter at the far end.
                children: rejoins
                    ? [
                        chevron(LucideIcons.chevronLeft),
                        const SizedBox(width: 6),
                        Expanded(child: _text(context)),
                        const SizedBox(width: 10),
                        tag,
                      ]
                    : [
                        tag,
                        const SizedBox(width: 10),
                        Expanded(child: _text(context)),
                        chevron(LucideIcons.chevronRight),
                      ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _text(BuildContext context) {
    final ride = this.ride;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: lost ? kMissedChangeColor : AppColors.black,
          ),
        ),
        const SizedBox(height: 3),
        Wrap(
          spacing: 5,
          runSpacing: 3,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (ride != null && (ride.displayName?.isNotEmpty ?? false))
              _badge(context, ride),
            Text(
              detail,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppColors.black.withValues(alpha: 0.55),
              ),
            ),
          ],
        ),
      ],
    );
  }

  static Widget _badge(BuildContext context, Leg leg) {
    final routeColor = lineColor(leg.routeColor);
    return RouteBadgePill(
      label: leg.displayName!,
      background: routeColor ?? AppColors.accentOf(context),
      foreground: routeColor == null
          ? AppColors.solidWhite
          : onLineColor(routeColor, leg.routeTextColor),
    );
  }
}

/// The walking rail carried on through a branch card's row, with the branch
/// curving off it into the card, or out of the card into it when the plan
/// [rejoins]. Grey and dashed like any stretch walked: a backup is a way
/// the rider could go, not a ride.
class _BranchPainter extends CustomPainter {
  const _BranchPainter({required this.spineCentre, this.rejoins = false});

  /// See [spineCentreOf].
  final double spineCentre;
  final bool rejoins;

  /// Matches the card's own top and bottom padding, so the curve meets the
  /// card's edge at its middle.
  static const double _top = 2;
  static const double _bottom = 8;

  static Paint get _pen => Paint()
    ..color = kStreetLegColor
    ..strokeWidth = JourneyMetrics.stroke
    ..strokeCap = StrokeCap.round
    ..style = PaintingStyle.stroke;

  /// Dashes laid from the end back, so the dash meeting the card always
  /// touches it.
  static void _dashed(Canvas canvas, Path path) {
    const step = JourneyMetrics.dash + JourneyMetrics.dashGap;
    for (final metric in path.computeMetrics()) {
      for (var d = metric.length; d > 0; d -= step) {
        final start = d - JourneyMetrics.dash;
        canvas.drawPath(metric.extractPath(start < 0 ? 0 : start, d), _pen);
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final x = spineCentre;
    _dashed(
      canvas,
      Path()
        ..moveTo(x, 0)
        ..lineTo(x, size.height),
    );
    final mid = _top + (size.height - _top - _bottom) / 2;
    if (rejoins) {
      // Drawn from the rail, so the dash meeting the card touches it. It
      // turns off the rail soon after leaving it: running up beside the
      // rail's own dashes, the two read as one thick line.
      final h = size.height;
      _dashed(
        canvas,
        Path()
          ..moveTo(x, h)
          ..cubicTo(
            x,
            h - (h - mid) * 0.3,
            x + _kBranchReach * 0.3,
            mid,
            x + _kBranchReach,
            mid,
          ),
      );
      return;
    }
    _dashed(
      canvas,
      Path()
        ..moveTo(x, 0)
        ..cubicTo(x, mid * 0.75, x + 6, mid, x + _kBranchReach, mid),
    );
  }

  @override
  bool shouldRepaint(_BranchPainter oldDelegate) =>
      oldDelegate.spineCentre != spineCentre || oldDelegate.rejoins != rejoins;
}
