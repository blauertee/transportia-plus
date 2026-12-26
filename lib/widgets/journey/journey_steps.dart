import 'package:flutter/widgets.dart';

import '../../models/itinerary.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../theme/journey_metrics.dart';
import '../../theme/readable_text_scaler.dart';
import '../../theme/text_formats.dart';
import '../../theme/ui_icons.dart';
import '../../utils/color_utils.dart';
import '../../utils/duration_formatter.dart';
import '../../utils/journey_colors.dart';
import '../../utils/leg_helper.dart';
import '../../utils/reported_time.dart';
import '../../utils/time_utils.dart';
import '../route_badge_pill.dart';
import 'plan_branch.dart' show spineCentreOf;
import 'spine_node.dart';
import 'spine_row.dart';

// PROTOTYPES, not used by any screen yet: the itinerary as steps. Every ring
// on the line is one thing to do, a place to be at or a ride to take. A place
// is named once, and the left column reads down as one clock: a time at each
// ring, and between two of them how long it takes from one to the next.

/// A line badge's height, which a ride's ring, time and platform centre on.
const double _kBadgeLine = 28;
const double _kNameLine = 20;
const double _kSmallLine = 16;

/// The least a tap needs.
const double _kTarget = 44;

/// How the line is drawn at one step, above its ring and below.
class StepRail {
  const StepRail({this.color, this.dashed = false, this.travelled = 0});

  final Color? color;
  final bool dashed;
  final double travelled;
}

/// The time at a step, how late that is, and how long it is to the next.
class StepTime extends StatelessWidget {
  const StepTime({
    super.key,
    this.time,
    this.lost = false,
    this.span,
    this.spanMeaning = '',
    this.line = _kNameLine,
  });

  final ReportedTime? time;

  /// It belongs to a cancelled ride.
  final bool lost;

  /// Struck too when [lost]; null after the last step.
  final Duration? span;

  /// What [span] is, for a screen reader: "to change", "on this ride".
  final String spanMeaning;

  /// The height of the step's first line, which the time centres on.
  final double line;

  static const double _lostAlpha = 0.45;

  @override
  Widget build(BuildContext context) {
    final time = this.time;
    final span = this.span;
    final delay = time?.delay;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: line),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: time == null ? null : _clock(time),
          ),
        ),
        if (delay != null && !lost)
          _small(
            context,
            formatDelay(delay),
            color: delayNoteColor(),
            spoken: delay.isNegative
                ? '${formatDuration(delay.inSeconds.abs())} early'
                : '${formatDuration(delay.inSeconds)} late',
          ),
        if (span != null && !lost) ...[
          const SizedBox(height: 4),
          _small(
            context,
            formatDuration(span.inSeconds),
            color: AppColors.muted,
            spoken: '${formatDuration(span.inSeconds)} $spanMeaning',
          ),
        ],
      ],
    );
  }

  Widget _clock(ReportedTime time) {
    final color = lost
        ? AppColors.black.withValues(alpha: _lostAlpha)
        : spineTimeColor(
            isLive: time.isLive,
            delay: time.delay,
            isArrival: false,
          );
    return Text(
      formatTime(time.shown),
      maxLines: 1,
      softWrap: false,
      style: TextFormats.body.copyWith(
        color: color,
        decoration: lost ? TextDecoration.lineThrough : null,
        decorationColor: color,
      ),
    );
  }

  /// One line, growing to the left when "12h 40m" is wider than the column.
  Widget _small(
    BuildContext context,
    String text, {
    required Color color,
    required String spoken,
  }) => SizedBox(
    height: _kSmallLine * textGrowthOf(context, TextFormats.footnote),
    child: OverflowBox(
      maxWidth: double.infinity,
      maxHeight: double.infinity,
      alignment: Alignment.centerRight,
      child: Text(
        text,
        semanticsLabel: spoken,
        maxLines: 1,
        softWrap: false,
        style: TextFormats.footnote.copyWith(color: color),
      ),
    ),
  );
}

/// The platform a train is due at, or a dash where it should have one and
/// the feed doesn't say.
class StepTrack extends StatelessWidget {
  const StepTrack(this.track, {super.key, this.line = _kNameLine});

  /// Null for a train whose platform isn't known.
  final String? track;
  final double line;

  @override
  Widget build(BuildContext context) {
    final track = this.track;
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: line),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          'Track ${track ?? '—'}',
          semanticsLabel: track == null ? 'Track not known yet' : null,
          maxLines: 1,
          softWrap: false,
          style: TextFormats.footnote.copyWith(
            color: AppColors.black.withValues(alpha: track == null ? 0.3 : 0.8),
          ),
        ),
      ),
    );
  }
}

/// [text] with a small [icon] after its last word, which it never leaves
/// for a line of its own.
class ChevronText extends StatelessWidget {
  const ChevronText(
    this.text, {
    super.key,
    this.icon = UiIcons.next,
    this.leading = const [],
    required this.style,
    required this.iconColor,
  });

  final String text;
  final IconData icon;

  /// Before [text], in a style of its own.
  final List<InlineSpan> leading;
  final TextStyle style;
  final Color iconColor;

  static const double _iconSize = 14;

  @override
  Widget build(BuildContext context) {
    final cut = text.lastIndexOf(' ') + 1;
    return Text.rich(
      TextSpan(
        children: [
          ...leading,
          if (cut > 0) TextSpan(text: text.substring(0, cut)),
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // The span itself is scaled with the text around it.
                Flexible(
                  child: Text(
                    text.substring(cut),
                    textScaler: TextScaler.noScaling,
                    style: style,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(icon, size: _iconSize, color: iconColor),
              ],
            ),
          ),
        ],
      ),
      style: style,
    );
  }
}

/// Words that do something, under the step they belong to: "Walk to Track 4 ›"
/// opens the map on that walk.
class StepLink extends StatelessWidget {
  const StepLink({
    super.key,
    required this.label,
    required this.meaning,
    this.icon = UiIcons.next,
    required this.onTap,
  });

  final String label;

  /// What a screen reader says: "Walk to Track 4, show on the map".
  final String meaning;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Semantics(
        button: true,
        label: meaning,
        excludeSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _kTarget),
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: 1,
            heightFactor: 1,
            child: ChevronText(
              label,
              icon: icon,
              style: TextFormats.footnote.copyWith(color: accent),
              iconColor: accent,
            ),
          ),
        ),
      ),
    );
  }
}

/// A place on the way, named once: where the journey starts, changes or
/// ends, and under it the way on from here.
class PlaceStep extends StatelessWidget {
  const PlaceStep({
    super.key,
    required this.icon,
    required this.iconMeaning,
    required this.name,
    this.isEnd = false,
    this.time,
    this.track,
    this.walk,
    this.notices,
    this.above = const StepRail(),
    this.below = const StepRail(),
    this.passed = false,
    this.onTap,
  });

  final IconData icon;
  final String iconMeaning;
  final String name;

  /// Its ring is filled.
  final bool isEnd;
  final StepTime? time;
  final StepTrack? track;

  /// The walk from here, which opens the map.
  final StepLink? walk;
  final Widget? notices;
  final StepRail above;
  final StepRail below;
  final bool passed;

  /// The departures from here.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = isEnd ? above.color ?? kStreetLegColor : kStreetLegColor;
    // Large text leaves a name no room beside the platform.
    final stacked = isTextLarge(context);
    return SpineRow(
      node: SpineNode(
        icon: icon,
        color: _faded(color, passed),
        filled: isEnd,
        semanticLabel: iconMeaning,
      ),
      railColor: below.color,
      railDashed: below.dashed,
      railTravelled: below.travelled,
      railTopInset: JourneyMetrics.ring,
      firstLineHeight: _kNameLine,
      time: time,
      meta: stacked ? null : track,
      onTap: onTap,
      body: Text(
        name,
        style: TextFormats.calloutMedium
            .onLine(_kNameLine)
            .copyWith(color: AppColors.black),
      ),
      footer: Padding(
        padding: EdgeInsets.only(bottom: walk == null || stacked ? 14 : 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [if (stacked) ?track, ?notices, ?walk],
        ),
      ),
    );
  }
}

/// A ride to take, led by what to look for on the platform: the line, which
/// way it goes, when and from where, all on the ring's own line.
class RideStep extends StatelessWidget {
  const RideStep({
    super.key,
    required this.ride,
    this.title,
    this.time,
    this.track,
    required this.isOpen,
    this.details,
    this.notices,
    this.link,
    this.below = const StepRail(),
    this.passed = false,
    required this.onToggle,
  });

  final Leg ride;

  /// In the stops' place for what has none to show, such as a shared
  /// scooter: its way on the map.
  final StepLink? link;

  /// In the badge's place for what has none: "Shared scooter".
  final String? title;
  final StepTime? time;
  final StepTrack? track;

  /// Whether its [details] show, and its stops under this step.
  final bool isOpen;
  final Widget? details;
  final Widget? notices;
  final StepRail below;
  final bool passed;
  final VoidCallback onToggle;

  String get _toggleLabel => switch (ride.intermediateStops.length) {
    0 => 'Details',
    1 => '1 stop',
    final count => '$count stops',
  };

  @override
  Widget build(BuildContext context) {
    final cancelled = ride.cancelled;
    final color = below.color ?? AppColors.accentOf(context);
    final stacked = isTextLarge(context);
    return SpineRow(
      node: SpineNode(
        icon: cancelled ? UiIcons.cancelled : legIcon(ride),
        color: cancelled ? AppColors.destructive : _faded(color, passed),
        semanticLabel: getTransitModeName(ride.mode),
      ),
      railColor: below.color,
      railDashed: below.dashed,
      railTravelled: below.travelled,
      railTopInset: JourneyMetrics.ring,
      firstLineHeight: _kBadgeLine,
      time: time,
      meta: stacked ? null : track,
      onTap: onToggle,
      body: _what(context),
      footer: Padding(
        padding: EdgeInsets.only(bottom: stacked ? 14 : 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (stacked) ?track,
            link ?? _toggle(context),
            ?notices,
            if (isOpen) ?details,
          ],
        ),
      ),
    );
  }

  /// The badge and which way the ride goes, on a line of its own where it
  /// does not fit beside it.
  Widget _what(BuildContext context) {
    final headsign = ride.headsign?.trim() ?? '';
    final title = this.title;
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (title != null)
          SizedBox(
            height: _kBadgeLine,
            child: Center(
              widthFactor: 1,
              child: Text(
                title,
                style: TextFormats.calloutMedium.copyWith(
                  color: AppColors.black,
                ),
              ),
            ),
          )
        else
          RideBadge(ride),
        if (headsign.isNotEmpty) Text(headsign, style: AppText.body),
      ],
    );
  }

  Widget _toggle(BuildContext context) {
    final accent = AppColors.accentOf(context);
    return Semantics(
      button: true,
      expanded: isOpen,
      // The whole step is the target; the words say so.
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 28),
        child: Align(
          alignment: Alignment.centerLeft,
          heightFactor: 1,
          child: ChevronText(
            _toggleLabel,
            icon: isOpen ? UiIcons.collapse : UiIcons.expand,
            iconColor: accent,
            style: TextFormats.footnote.copyWith(color: accent),
            leading: [
              if (ride.cancelled)
                TextSpan(
                  text: 'Cancelled · ',
                  style: TextStyle(color: AppColors.destructive),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Backup from here", where a plan's card would leave the line: the place
/// on it that a backup would take.
class BackupBranch extends StatelessWidget {
  const BackupBranch({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final spine = spineCentreOf(context);
    return CustomPaint(
      painter: _BranchPainter(spine),
      child: Padding(
        padding: EdgeInsets.only(
          left: spine + JourneyMetrics.gutter / 2 + JourneyMetrics.gap,
          right: JourneyMetrics.screenPadding,
        ),
        child: Align(
          alignment: Alignment.centerLeft,
          heightFactor: 1,
          child: StepLink(
            label: 'Backup from here',
            meaning: 'Backup from here: other ways on from this change',
            onTap: onTap,
          ),
        ),
      ),
    );
  }
}

/// The walked line carried on, and a branch leaving it for the words beside
/// it, as for the card of a plan.
class _BranchPainter extends CustomPainter {
  const _BranchPainter(this.spine);

  final double spine;

  /// Where the words are centred, and where the branch ends before them.
  static const double _middle = _kTarget / 2;
  static const double _reach =
      JourneyMetrics.gutter / 2 + JourneyMetrics.gap - 6;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = kStreetLegColor
      ..strokeWidth = JourneyMetrics.stroke
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final line = Path()
      ..moveTo(spine, 0)
      ..lineTo(spine, size.height);
    final branch = Path()
      ..moveTo(spine, 0)
      ..cubicTo(
        spine,
        _middle * 0.75,
        spine + 6,
        _middle,
        spine + _reach,
        _middle,
      );
    const step = JourneyMetrics.dash + JourneyMetrics.dashGap;
    for (final path in [line, branch]) {
      for (final metric in path.computeMetrics()) {
        for (var end = metric.length; end > 0; end -= step) {
          final start = end - JourneyMetrics.dash;
          canvas.drawPath(metric.extractPath(start < 0 ? 0 : start, end), pen);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_BranchPainter old) => old.spine != spine;
}

/// A ride's line badge at the size the itinerary leads with.
class RideBadge extends StatelessWidget {
  const RideBadge(this.ride, {super.key});

  final Leg ride;

  static const _padding = EdgeInsets.symmetric(horizontal: 8, vertical: 4);

  @override
  Widget build(BuildContext context) {
    final name = ride.displayName?.trim() ?? '';
    final label = name.isEmpty ? getTransitModeName(ride.mode) : name;
    if (ride.cancelled) {
      return RouteBadgePill.cancelled(
        label: label,
        padding: _padding,
        format: TextFormats.calloutMedium,
      );
    }
    return RouteBadgePill(
      label: label,
      background: lineColorOrAccent(context, ride.routeColor),
      foreground: onLineColorOrAccent(ride.routeColor, ride.routeTextColor),
      padding: _padding,
      format: TextFormats.calloutMedium,
    );
  }
}

Color _faded(Color color, bool passed) =>
    passed ? color.withValues(alpha: color.a * 0.3) : color;
