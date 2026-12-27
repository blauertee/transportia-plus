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
import '../../utils/journey_progress.dart';
import '../../utils/leg_helper.dart';
import '../../utils/reported_time.dart';
import '../../utils/time_utils.dart';
import '../route_badge_pill.dart';
import 'plan_branch.dart' show spineCentreOf;
import 'spine_node.dart';
import 'spine_row.dart';

// PROTOTYPES, not used by any screen yet: the itinerary as steps. Every ring
// on the line is one thing to do, a place to be at or a ride to take. A place
// is named once. The left column holds clock times and nothing else.

/// A line badge's height, which a ride's ring, time and platform centre on.
const double _kBadgeLine = 28;
const double _kNameLine = 20;
const double _kSmallLine = 16;

/// The least a tap needs.
const double _kTarget = 44;

/// What can't be reached any more: faint, and struck where it is a time.
const double _kLostAlpha = 0.45;

/// "Track 4", or "Track —" where a train should have one and the feed
/// doesn't say. Never broken over two lines.
String trackLabel(String? track) => 'Track ${track ?? '—'}';

/// How the line is drawn at one step, below its ring.
class StepRail {
  const StepRail({this.color, this.dashed = false, this.travelled = 0});

  /// For what comes after a break: nobody gets there on it.
  StepRail.lost({this.dashed = false})
    : color = AppColors.black.withValues(alpha: 0.2),
      travelled = 0;

  final Color? color;
  final bool dashed;
  final double travelled;
}

/// The time at a step, and under it how late that is.
class StepTime extends StatelessWidget {
  const StepTime({
    super.key,
    required this.time,
    this.lost = false,
    this.line = _kNameLine,
  });

  final ReportedTime? time;

  /// Of a cancelled ride, or after one: struck through.
  final bool lost;

  /// The height of the step's first line, which the time centres on.
  final double line;

  @override
  Widget build(BuildContext context) {
    final time = this.time;
    final delay = lost ? null : time?.delay;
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
        if (delay != null) _delay(context, delay),
      ],
    );
  }

  Widget _clock(ReportedTime time) {
    final color = lost
        ? AppColors.black.withValues(alpha: _kLostAlpha)
        : spineTimeColor(
            isLive: time.isLive,
            delay: time.delay,
            isArrival: false,
          );
    final text = formatTime(time.shown);
    return Text(
      text,
      semanticsLabel: lost ? '$text, out of reach' : null,
      maxLines: 1,
      softWrap: false,
      style: TextFormats.body.copyWith(
        color: color,
        decoration: lost ? TextDecoration.lineThrough : null,
        decorationColor: color,
      ),
    );
  }

  Widget _delay(BuildContext context, Duration delay) {
    final by = formatDuration(delay.inSeconds.abs());
    return SizedBox(
      height: _kSmallLine * textGrowthOf(context, TextFormats.footnote),
      child: Text(
        formatDelay(delay),
        semanticsLabel: delay.isNegative ? '$by early' : '$by late',
        maxLines: 1,
        softWrap: false,
        style: TextFormats.footnote.copyWith(color: delayNoteColor()),
      ),
    );
  }
}

/// The platform of a step, on its right: the one to go to strong, the one
/// the rider gets in at quiet.
class StepTrack extends StatelessWidget {
  const StepTrack.toBoard(this.track, {super.key, this.line = _kBadgeLine})
    : _quiet = false;

  const StepTrack.arriving(String this.track, {super.key})
    : line = _kNameLine,
      _quiet = true;

  /// Null for a train whose platform isn't known.
  final String? track;
  final double line;
  final bool _quiet;

  @override
  Widget build(BuildContext context) {
    final track = this.track;
    final style = _quiet || track == null
        ? TextFormats.footnote.copyWith(color: AppColors.faint)
        : AppText.body;
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: line),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          trackLabel(track),
          semanticsLabel: track == null ? 'Track not known yet' : null,
          maxLines: 1,
          softWrap: false,
          style: style,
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

  /// Where a line may end: a long name breaks at its hyphens too, so the
  /// part the icon holds on to is never wider than it has to be.
  static final RegExp _breaks = RegExp('[ -]');

  @override
  Widget build(BuildContext context) {
    final cut = text.lastIndexOf(_breaks) + 1;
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
                Flexible(
                  child: Text(
                    text.substring(cut),
                    // The span itself is scaled with the text around it.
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

/// Words that do something, under the step they belong to: "3m walk ›"
/// opens the map on that walk.
class StepLink extends StatelessWidget {
  const StepLink({
    super.key,
    this.before,
    this.beforeColor,
    required this.label,
    required this.meaning,
    this.icon = UiIcons.next,
    required this.onTap,
  });

  /// Said before the link and not part of it: "11m ·".
  final String? before;

  /// Quiet where null.
  final Color? beforeColor;
  final String label;

  /// What a screen reader says: "3m walk to Track 4, show on the map".
  final String meaning;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final before = this.before;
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
              leading: [
                if (before != null)
                  TextSpan(
                    text: '$before ',
                    style: TextStyle(color: beforeColor ?? AppColors.muted),
                  ),
              ],
              style: TextFormats.footnote.copyWith(color: accent),
              iconColor: accent,
            ),
          ),
        ),
      ),
    );
  }
}

/// How long there is to change and where to: "3m to change to Track 4". The
/// one place on the line that says so when it gets tight, then on the
/// caution's fill and with its icon.
class ChangeLine extends StatelessWidget {
  const ChangeLine({super.key, required this.text, this.isTight = false});

  final String text;
  final bool isTight;

  /// [to] is the platform or the stop the next ride leaves from; null where
  /// it isn't known.
  static String wording(Duration gap, String? to) {
    final time = formatDuration(gap.inSeconds);
    return to == null ? '$time to change' : '$time to change to $to';
  }

  @override
  Widget build(BuildContext context) {
    final words = Text(text, style: AppText.body);
    if (!isTight) return words;
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.alertIcon.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(UiIcons.warning, size: 18, color: AppColors.alertIcon),
          const SizedBox(width: 8),
          Expanded(child: words),
        ],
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
    this.isLost = false,
    this.isReached = false,
    this.time,
    this.track,
    this.change,
    this.links = const [],
    this.notices,
    this.ringColor,
    this.below = const StepRail(),
    this.passed = false,
    this.onTap,
  });

  final IconData icon;
  final String iconMeaning;
  final String name;

  /// Its ring is filled.
  final bool isEnd;

  /// Out of reach since a ride before it is cancelled.
  final bool isLost;

  /// Another plan still gets here, though this one is [isLost]: a place to go
  /// to like any other, at another time.
  final bool isReached;
  final StepTime? time;
  final StepTrack? track;
  final ChangeLine? change;

  /// The walk from here on the map, a backup, another plan.
  final List<StepLink> links;
  final Widget? notices;

  /// The street grey where null.
  final Color? ringColor;
  final StepRail below;
  final bool passed;

  /// The departures from here.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    // Large text leaves a name no room beside the platform.
    final stacked = isTextLarge(context);
    final track = this.track;
    final faint = isLost && !isReached;
    return SpineRow(
      node: SpineNode(
        icon: icon,
        color: _ring(ringColor ?? kStreetLegColor, passed, faint),
        filled: isEnd && !isLost,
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
            .copyWith(color: faint ? AppColors.faint : AppColors.black),
      ),
      footer: Padding(
        padding: EdgeInsets.only(bottom: links.isEmpty || stacked ? 14 : 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (stacked) ?track,
            if (change case final change?) ...[
              const SizedBox(height: 4),
              change,
            ],
            ?notices,
            if (links.isNotEmpty)
              Wrap(spacing: 20, runSpacing: stacked ? 6 : 0, children: links),
          ],
        ),
      ),
    );
  }
}

/// A ride to take, led by what to look for on the platform: when, the line,
/// which way it goes and from where, on the ring's own line.
class RideStep extends StatelessWidget {
  const RideStep({
    super.key,
    required this.ride,
    this.title,
    this.isLost = false,
    this.time,
    this.track,
    required this.isOpen,
    this.notices,
    this.link,
    this.plans,
    this.below = const StepRail(),
    this.passed = false,
    required this.onToggle,
  });

  final Leg ride;

  /// In the badge's place for what has none: "Shared scooter".
  final String? title;

  /// Out of reach since a ride before it is cancelled.
  final bool isLost;
  final StepTime? time;
  final StepTrack? track;

  /// Whether its stops show, and what else is known, under this step.
  final bool isOpen;
  final Widget? notices;

  /// In the stops' place for what has none to show, such as a shared
  /// scooter: its way on the map.
  final StepLink? link;

  /// The other plans that leave from here, for when this ride is missed.
  final Widget? plans;
  final StepRail below;
  final bool passed;

  /// A tap anywhere on the ride.
  final VoidCallback onToggle;

  String get _stops => switch (ride.intermediateStops.length) {
    0 => 'Details',
    1 => '1\u00A0stop',
    final count => '$count\u00A0stops',
  };

  @override
  Widget build(BuildContext context) {
    final cancelled = ride.cancelled;
    final color = below.color ?? AppColors.accentOf(context);
    final stacked = isTextLarge(context);
    return SpineRow(
      node: SpineNode(
        icon: cancelled ? UiIcons.cancelled : legIcon(ride),
        color: cancelled ? AppColors.destructive : _ring(color, passed, isLost),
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
      body: RideTitle(ride, title: title, isLost: isLost),
      footer: Padding(
        padding: EdgeInsets.only(bottom: stacked ? 14 : 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (stacked) ?track,
            link ?? _about(context),
            ?notices,
            ?plans,
          ],
        ),
      ),
    );
  }

  /// How long it takes, and the stops to unfold.
  Widget _about(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final takes = formatDuration(
      ride.endTime.difference(ride.startTime).inSeconds,
    );
    const padding = EdgeInsets.only(top: 4, bottom: 6);
    if (isLost) {
      return Padding(
        padding: padding,
        child: Text(takes, style: AppText.subtitle),
      );
    }
    return Semantics(
      button: true,
      expanded: isOpen,
      child: Padding(
        padding: padding,
        child: ChevronText(
          _stops,
          icon: isOpen ? UiIcons.collapse : UiIcons.expand,
          iconColor: accent,
          style: TextFormats.footnote.copyWith(color: accent),
          leading: [
            TextSpan(
              text: ride.cancelled ? 'Cancelled · ' : '$takes · ',
              style: TextStyle(
                color: ride.cancelled ? AppColors.destructive : AppColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A ride's badge and which way it goes, on a line of its own where that
/// does not fit beside it.
class RideTitle extends StatelessWidget {
  const RideTitle(this.ride, {super.key, this.title, this.isLost = false});

  final Leg ride;
  final String? title;
  final bool isLost;

  @override
  Widget build(BuildContext context) {
    final headsign = ride.headsign?.trim() ?? '';
    final title = this.title;
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (title != null)
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _kBadgeLine),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Text(
                title,
                style: TextFormats.calloutMedium.copyWith(
                  color: AppColors.black,
                ),
              ),
            ),
          )
        else
          RideBadge(ride, isLost: isLost),
        if (headsign.isNotEmpty)
          Text(headsign, style: isLost ? AppText.bodyFaint : AppText.body),
      ],
    );
  }
}

/// A ride's line badge at the size the itinerary leads with.
class RideBadge extends StatelessWidget {
  const RideBadge(this.ride, {super.key, this.isLost = false});

  final Leg ride;

  /// Runs, but the rider won't be there: without its line's colour, and not
  /// in the red of one that doesn't.
  final bool isLost;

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
      background: isLost
          ? AppColors.black.withValues(alpha: 0.08)
          : lineColorOrAccent(context, ride.routeColor),
      foreground: isLost
          ? AppColors.faint
          : onLineColorOrAccent(ride.routeColor, ride.routeTextColor),
      padding: _padding,
      format: TextFormats.calloutMedium,
    );
  }
}

/// Another plan as a card, once it matters: the change it is for got tight,
/// or the ride it replaces doesn't run. Until then a [StepLink] says it.
class PlanCard extends StatelessWidget {
  /// After the ride it is an alternative to, on that ride's [rail].
  const PlanCard({
    super.key,
    required this.title,
    required this.detail,
    this.ride,
    this.isLost = false,
    required this.rail,
    required this.onTap,
  }) : _branches = false;

  /// Before a ride that doesn't run, where the rider goes on with this plan
  /// instead: a branch leaves the line for it.
  const PlanCard.branching({
    super.key,
    required this.title,
    required this.detail,
    this.ride,
    this.isLost = false,
    required this.onTap,
  }) : _branches = true,
       rail = const StepRail(color: kStreetLegColor, dashed: true);

  /// "Plan C if you miss this change".
  final String title;

  /// "09:55 · arr 11:26".
  final String detail;

  /// The ride of it to board here.
  final Leg? ride;

  /// It no longer works; [detail] says why.
  final bool isLost;
  final StepRail rail;
  final bool _branches;
  final VoidCallback onTap;

  /// How far right of the line a branch ends in its card.
  static const double _reach = 28;
  static const double _below = 8;

  @override
  Widget build(BuildContext context) {
    final card = Padding(
      padding: const EdgeInsets.only(bottom: _below),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Semantics(
          button: true,
          child: _PlanFace(
            title: title,
            detail: detail,
            ride: ride,
            isLost: isLost,
          ),
        ),
      ),
    );
    if (!_branches) {
      return SpineRow(
        node: const SizedBox.shrink(),
        nodeCenter: 0,
        firstLineHeight: 0,
        railColor: rail.color,
        railDashed: rail.dashed,
        railTravelled: rail.travelled,
        body: card,
      );
    }
    final spine = spineCentreOf(context);
    return CustomPaint(
      painter: _BranchPainter(spine),
      child: Padding(
        padding: EdgeInsets.only(
          left: spine + _reach,
          right: JourneyMetrics.screenPadding,
        ),
        child: card,
      ),
    );
  }
}

/// The face of a plan's card: what it is for, and the ride to take with it.
class _PlanFace extends StatelessWidget {
  const _PlanFace({
    required this.title,
    required this.detail,
    this.ride,
    this.isLost = false,
  });

  final String title;
  final String detail;
  final Leg? ride;
  final bool isLost;

  @override
  Widget build(BuildContext context) {
    final ride = this.ride;
    final accent = AppColors.accentOf(context);
    return Container(
      constraints: const BoxConstraints(minHeight: _kTarget),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: AppColors.black.withValues(alpha: 0.035),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextFormats.footnote.copyWith(
                    color: isLost ? kMissedChangeColor : AppColors.black,
                  ),
                ),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 6,
                  runSpacing: 3,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (ride?.displayName?.isNotEmpty ?? false)
                      RouteBadgePill(
                        label: ride!.displayName!,
                        background: lineColorOrAccent(context, ride.routeColor),
                        foreground: onLineColorOrAccent(
                          ride.routeColor,
                          ride.routeTextColor,
                        ),
                      ),
                    Text(detail, style: AppText.caption),
                  ],
                ),
              ],
            ),
          ),
          Icon(
            UiIcons.next,
            size: 18,
            color: isLost ? AppColors.black.withValues(alpha: 0.3) : accent,
          ),
        ],
      ),
    );
  }
}

/// Another plan whose way comes in at the station below: "Plan B gets here
/// 12:33, 1h 5m later". It took another way there, so its line comes from the
/// side and curves down into that station, while a plan that leaves here
/// stands under the ride it replaces.
///
/// Before the station and not in it, so that nothing comes between the change
/// and the next ride.
class JoiningPlan extends StatelessWidget {
  /// One line, while this plan works.
  const JoiningPlan({
    super.key,
    required this.text,
    required this.meaning,
    required this.rail,
    this.stationTop = _ringTop,
    required this.onTap,
  }) : detail = null,
       ride = null;

  /// Once this plan breaks before that station: the way it is still reached,
  /// with the [ride] the other plan goes on with from there.
  const JoiningPlan.card({
    super.key,
    required this.text,
    required String this.detail,
    this.ride,
    required this.rail,
    this.stationTop = _ringTop,
    required this.onTap,
  }) : meaning = text;

  final String text;
  final String meaning;
  final String? detail;
  final Leg? ride;

  /// This plan's own ride, running past on the left.
  final StepRail rail;

  /// Where the station's mark begins, below this row's end.
  final double stationTop;
  final VoidCallback onTap;

  /// A ring starts at its row's top.
  static const double _ringTop = 0;

  @override
  Widget build(BuildContext context) {
    final detail = this.detail;
    return CustomPaint(
      foregroundPainter: _JoiningPainter(
        spineCentreOf(context),
        stationTop: stationTop,
        below: detail == null ? 0 : PlanCard._below,
      ),
      child: SpineRow(
        node: const SizedBox.shrink(),
        nodeCenter: 0,
        firstLineHeight: 0,
        railColor: rail.color,
        railDashed: rail.dashed,
        railTravelled: rail.travelled,
        body: detail == null
            ? StepLink(label: text, meaning: meaning, onTap: onTap)
            : Padding(
                padding: const EdgeInsets.only(bottom: PlanCard._below),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onTap,
                  child: Semantics(
                    button: true,
                    child: _PlanFace(title: text, detail: detail, ride: ride),
                  ),
                ),
              ),
      ),
    );
  }
}

/// The other plan's way: from the words, down into the station's mark.
class _JoiningPainter extends CustomPainter {
  const _JoiningPainter(
    this.spine, {
    required this.stationTop,
    required this.below,
  });

  final double spine;
  final double stationTop;
  final double below;

  /// From the line to where the words begin, and the air before them.
  static const double _reach =
      JourneyMetrics.gutter / 2 + JourneyMetrics.gap - 5;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = (size.height - below) / 2;
    final end = size.height + stationTop;
    // Laid from the station back, so the dash that meets it touches it.
    _drawDashed(
      canvas,
      Path()
        ..moveTo(spine + _reach, middle)
        ..cubicTo(
          spine + _reach * 0.45,
          middle,
          spine + _reach * 0.35,
          middle + (end - middle) * 0.35,
          spine,
          end,
        ),
    );
  }

  @override
  bool shouldRepaint(_JoiningPainter old) =>
      old.spine != spine || old.stationTop != stationTop || old.below != below;
}

/// Grey and dashed like any stretch walked: another plan's way is one the
/// rider could go, not a ride. Laid from the end back.
void _drawDashed(Canvas canvas, Path path) {
  final pen = Paint()
    ..color = kStreetLegColor
    ..strokeWidth = JourneyMetrics.stroke
    ..strokeCap = StrokeCap.round
    ..style = PaintingStyle.stroke;
  const step = JourneyMetrics.dash + JourneyMetrics.dashGap;
  for (final metric in path.computeMetrics()) {
    for (var end = metric.length; end > 0; end -= step) {
      final start = end - JourneyMetrics.dash;
      canvas.drawPath(metric.extractPath(start < 0 ? 0 : start, end), pen);
    }
  }
}

/// The walked line carried on, and a branch leaving it into the card.
class _BranchPainter extends CustomPainter {
  const _BranchPainter(this.spine);

  final double spine;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = (size.height - PlanCard._below) / 2;
    final line = Path()
      ..moveTo(spine, 0)
      ..lineTo(spine, size.height);
    final branch = Path()
      ..moveTo(spine, 0)
      ..cubicTo(
        spine,
        middle * 0.75,
        spine + 6,
        middle,
        spine + PlanCard._reach,
        middle,
      );
    _drawDashed(canvas, line);
    _drawDashed(canvas, branch);
  }

  @override
  bool shouldRepaint(_BranchPainter old) => old.spine != spine;
}

/// Where a broken journey stops working, in words, over what comes after:
/// "Out of reach without ICE 597".
class OutOfReachNote extends StatelessWidget {
  const OutOfReachNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final rail = StepRail.lost();
    return SpineRow(
      node: const SizedBox.shrink(),
      nodeCenter: 10,
      firstLineHeight: _kSmallLine,
      railColor: rail.color,
      body: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(text, style: AppText.footnote),
      ),
    );
  }
}

Color _ring(Color color, bool passed, bool lost) {
  if (lost) return AppColors.black.withValues(alpha: 0.25);
  return passed ? color.withValues(alpha: color.a * kTravelledOpacity) : color;
}
