import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../models/itinerary.dart';
import '../../theme/app_colors.dart';
import '../../theme/readable_text_scaler.dart';
import '../../theme/text_formats.dart';
import '../../utils/color_utils.dart';
import '../../utils/journey_bars.dart';
import '../../utils/journey_colors.dart';
import '../../utils/leg_helper.dart';
import '../../utils/time_utils.dart';
import '../plan_letter_tag.dart';
import 'place_pin.dart';

/// The Mesh's corners, which a bar shares.
const double _kRadius = 6;

const double _kIcon = 14;
const double _kIconGap = 3;
const double _kPadding = 4;

/// A bar with its icon alone.
const double _kSquare = 22;

/// A bar's height at the usual text size, and the least it keeps above and
/// below its name at a larger one.
const double _kHeight = 24;
const double _kNameMargin = 3;

const double _kStripHeight = 6;
const double _kLineHeight = 1.5;

/// The mark on a change that is likely missed, or at risk.
const double _kMark = 14;
const double _kMarkIcon = 10;

/// What the app shows of what no longer works: a plan's row, or the rides of
/// one after it breaks.
const double kLostOpacity = 0.35;

const TextStyle _kName = TextFormats.captionMedium;

/// How big bars are with the text at the size it has here.
class JourneyBarSize {
  JourneyBarSize.of(BuildContext context)
    : _style = DefaultTextStyle.of(context).style.merge(_kName),
      _scaler = MediaQuery.textScalerOf(context);

  final TextStyle _style;
  final TextScaler _scaler;
  final Map<String, Size> _measured = {};

  late final double height = math.max(
    _kHeight,
    _measure('0').height + 2 * _kNameMargin,
  );

  /// See [BarWidth].
  double widthOf(String? name) => name == null
      ? _kSquare
      : math.max(
          _kSquare,
          2 * _kPadding + _kIcon + _kIconGap + _measure(name).width + 2,
        );

  Size _measure(String text) => _measured.putIfAbsent(text, () {
    final painter = TextPainter(
      text: TextSpan(text: text, style: _style),
      textDirection: TextDirection.ltr,
      textScaler: _scaler,
      maxLines: 1,
    )..layout();
    final size = Size(painter.width.ceilToDouble(), painter.height);
    painter.dispose();
    return size;
  });
}

/// The space between a journey's bars and the times beside them.
const double kJourneyTimeGap = 8;

/// The space between a plan's letter and the time after it.
const double kPlanLetterGap = 6;

/// When a journey leaves or gets in, beside its bars: digits all one width,
/// so that times under each other line up. [isFaint] for one that says
/// nothing new; [isMissed] for an arrival that won't be made; [isMarked]
/// for the first arrival among search results.
class JourneyTime extends StatelessWidget {
  const JourneyTime(
    this.time, {
    super.key,
    this.isFaint = false,
    this.isMissed = false,
    this.isMarked = false,
  });

  final DateTime time;
  final bool isFaint;
  final bool isMissed;
  final bool isMarked;

  static const TextStyle _format = TextStyle(
    fontFeatures: [FontFeature.tabularFigures()],
  );

  /// The width any time fits in.
  static double widthIn(BuildContext context) {
    final painter = TextPainter(
      text: TextSpan(
        text: '00:00',
        style: DefaultTextStyle.of(
          context,
        ).style.merge(TextFormats.caption).merge(_format),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width.ceilToDouble() + 1;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final color = isMarked
        ? AppColors.accentOf(context)
        : AppColors.black.withValues(alpha: isFaint || isMissed ? 0.4 : 0.85);
    return Text(
      formatTime(time),
      maxLines: 1,
      softWrap: false,
      style: TextFormats.caption
          .merge(_format)
          .copyWith(
            color: color,
            decoration: isMissed ? TextDecoration.lineThrough : null,
            decorationColor: color,
          ),
    );
  }
}

/// A journey as [JourneyBars] between when it leaves and when it gets in,
/// as a trip's plans are drawn; the bars under the times for large text.
class TimedJourneyBars extends StatelessWidget {
  const TimedJourneyBars({
    super.key,
    required this.itinerary,
    this.isFirstToArrive = false,
    this.planLetter,
  });

  final Itinerary itinerary;

  /// Whether it gets in first among search results, which marks when.
  final bool isFirstToArrive;

  /// Which plan of a saved trip it is, if any: before the times, as in the
  /// trip's own rows.
  final String? planLetter;

  @override
  Widget build(BuildContext context) {
    final plan = [
      if (planLetter case final letter?) ...[
        PlanLetterTag.outlined(letter: letter),
        const SizedBox(width: kPlanLetterGap),
      ],
    ];
    final departure = JourneyTime(itinerary.startTime);
    final arrival = JourneyTime(itinerary.endTime, isMarked: isFirstToArrive);
    final bars = JourneyBars(itinerary: itinerary);
    if (isTextLarge(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [...plan, departure, const Spacer(), arrival]),
          const SizedBox(height: 4),
          bars,
        ],
      );
    }
    // Columns of one width, so that the bars of cards under each other
    // start and end alike.
    final width = JourneyTime.widthIn(context);
    return Row(
      children: [
        ...plan,
        SizedBox(width: width, child: departure),
        const SizedBox(width: kJourneyTimeGap),
        Expanded(child: bars),
        const SizedBox(width: kJourneyTimeGap),
        SizedBox(
          width: width,
          child: Align(alignment: Alignment.centerRight, child: arrival),
        ),
      ],
    );
  }
}

/// A journey as a row of bars over the whole width: each ride in its line's
/// colour with its icon and as much of its name as fits, as long as it
/// takes, and each longer walk a grey square between them.
class JourneyBars extends StatelessWidget {
  const JourneyBars({super.key, required this.itinerary});

  final Itinerary itinerary;

  @override
  Widget build(BuildContext context) {
    final size = JourneyBarSize.of(context);
    return Semantics(
      label: journeyInWords(itinerary),
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, constraints) => JourneyBarRow(
          bars: layOutJourney(
            journeyBarsOf(itinerary),
            constraints.maxWidth,
            size.widthOf,
          ),
          height: size.height,
        ),
      ),
    );
  }
}

/// The rides of [itinerary], and its longer walks, read out in order.
String journeyInWords(Itinerary itinerary) => [
  for (final bar in journeyBarsOf(itinerary))
    if (bar.leg.isRide)
      rideInWords(bar.leg)
    else
      '${getTransitModeName(bar.leg.mode)} ${bar.minutes.round()} min',
].join(', ');

String rideInWords(Leg ride) {
  final name = rideNameOf(ride) ?? getTransitModeName(ride.mode);
  return ride.cancelled ? '$name cancelled' : name;
}

/// How one row of several stands out from the others.
class JourneyBarLook {
  const JourneyBarLook({
    this.strips = const {},
    this.lost = const {},
    this.missed,
    this.atRisk,
  });

  /// The bars drawn as thin strips, by key: what the row shares with
  /// those above it, one of which has it in full.
  final Set<String> strips;

  /// The bars the rider no longer gets to, once the journey breaks: faint.
  final Set<String> lost;

  /// The ride the change before is likely missed for, or at risk: a mark
  /// stands between the two.
  final String? missed;
  final String? atRisk;

  /// The rides with a mark in front of them.
  Set<String> get marked => {?missed, ?atRisk};
}

/// A pin at an end of a row, its middle at [middle].
typedef PlacedPin = ({String mark, double middle, bool isFaint});

/// Bars where they were laid out, as one row.
class JourneyBarRow extends StatelessWidget {
  const JourneyBarRow({super.key, required this.bars, required this.height})
    : look = null,
      startPin = null,
      endPin = null,
      pinScale = 1;

  /// One of several rows on the same time axis, a thin line running behind
  /// its bars from the first to the last.
  const JourneyBarRow.compared({
    super.key,
    required this.bars,
    required this.height,
    required JourneyBarLook this.look,
    this.startPin,
    this.endPin,
    this.pinScale = 1,
  });

  final List<PlacedBar> bars;
  final double height;
  final JourneyBarLook? look;

  /// Which place the journey starts at and ends at, where that differs
  /// between the rows.
  final PlacedPin? startPin;
  final PlacedPin? endPin;
  final double pinScale;

  @override
  Widget build(BuildContext context) {
    final look = this.look;
    return SizedBox(
      height: height,
      child: bars.isEmpty
          ? null
          : Stack(
              clipBehavior: Clip.none,
              children: [
                if (look != null) _line(),
                if (startPin case final pin?) ...[
                  _way(pin.middle, bars.first.left + _kRadius / 2),
                  _pin(pin),
                ],
                if (endPin case final pin?) ...[
                  _way(bars.last.right - _kRadius / 2, pin.middle),
                  _pin(pin),
                ],
                for (final placed in bars) _placed(context, placed, look),
                if (look != null) ..._marks(look),
              ],
            ),
    );
  }

  // Its ends under the bars', which are round.
  Widget _line() =>
      _way(bars.first.left + _kRadius / 2, bars.last.right - _kRadius / 2);

  Widget _pin(PlacedPin pin) {
    final size = PlacePin.size * pinScale;
    return Positioned(
      left: pin.middle - size.width / 2,
      top: (height - size.height) / 2,
      child: PlacePin(mark: pin.mark, isFaint: pin.isFaint, scale: pinScale),
    );
  }

  Widget _way(double from, double to) => Positioned(
    left: from,
    width: math.max(0, to - from),
    top: (height - _kLineHeight) / 2,
    height: _kLineHeight,
    child: ColoredBox(color: kStreetLegColor.withValues(alpha: 0.6)),
  );

  /// On the line, halfway between the bars either side of the change.
  Iterable<Widget> _marks(JourneyBarLook look) sync* {
    for (var i = 1; i < bars.length; i++) {
      final key = bars[i].bar.key;
      if (!look.marked.contains(key)) continue;
      yield Positioned(
        left: (bars[i - 1].right + bars[i].left - _kMark) / 2,
        top: (height - _kMark) / 2,
        child: ChangeMark(isMissed: key == look.missed),
      );
    }
  }

  Widget _placed(BuildContext context, PlacedBar placed, JourneyBarLook? look) {
    final key = placed.bar.key;
    if (look != null && look.strips.contains(key)) {
      return Positioned(
        left: placed.left,
        width: placed.width,
        top: (height - _kStripHeight) / 2,
        height: _kStripHeight,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: _fillOf(context, placed.bar.leg),
            borderRadius: BorderRadius.circular(_kStripHeight / 2),
          ),
        ),
      );
    }
    return Positioned(
      left: placed.left,
      width: placed.width,
      top: 0,
      height: height,
      child: _Bar(
        placed: placed,
        isLost: look != null && look.lost.contains(key),
      ),
    );
  }
}

/// On the way between two rides whose change is likely missed (a ✕), or at
/// risk (a !).
class ChangeMark extends StatelessWidget {
  const ChangeMark({super.key, required this.isMissed});

  final bool isMissed;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: _kMark,
      height: _kMark,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: isMissed ? AppColors.destructive : AppColors.alertIcon,
        shape: BoxShape.circle,
      ),
      child: isMissed
          ? Icon(LucideIcons.x, size: _kMarkIcon, color: AppColors.onFill)
          : Text(
              '!',
              // Part of the mark, which is no bigger with larger text.
              textScaler: TextScaler.noScaling,
              style: TextFormats.tinySemibold
                  .onLine(_kMark)
                  .copyWith(color: AppColors.onFill),
            ),
    );
  }
}

/// [leg]'s colour: its line's, or the accent for a line without one; a grey
/// for a street leg.
Color _fillOf(BuildContext context, Leg leg) => leg.isRide
    ? lineColor(leg.routeColor) ?? AppColors.accentOf(context)
    : kStreetLegColor;

/// A bar in full. A cancelled ride's is red, its name struck through,
/// wherever the journey is shown.
class _Bar extends StatelessWidget {
  const _Bar({required this.placed, required this.isLost});

  final PlacedBar placed;

  /// See [JourneyBarLook.lost].
  final bool isLost;

  @override
  Widget build(BuildContext context) {
    final leg = placed.bar.leg;
    final isCancelled = leg.cancelled;
    final Color ink;
    final Color wash;
    if (isCancelled) {
      (:ink, :wash) = cancelledRideColors();
    } else if (!leg.isRide) {
      ink = AppColors.black.withValues(alpha: 0.65);
      wash = AppColors.black.withValues(alpha: 0.08);
    } else {
      final routeColor = lineColor(leg.routeColor);
      ink = routeColor == null
          ? AppColors.onFill
          : onLineColor(routeColor, leg.routeTextColor);
      wash = _fillOf(context, leg);
    }
    final bar = DecoratedBox(
      decoration: BoxDecoration(
        // Over the card's own colour, so that the line behind the bars
        // doesn't show through a wash.
        color: Color.alphaBlend(wash, AppColors.white),
        borderRadius: BorderRadius.circular(_kRadius),
        border: isCancelled
            ? Border.all(color: ink.withValues(alpha: 0.5))
            : null,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Smaller only where more bars than squares fit.
          Icon(
            getLegIcon(leg.mode),
            size: math.min(_kIcon, placed.width),
            color: ink,
          ),
          if (placed.name case final name?) ...[
            const SizedBox(width: _kIconGap),
            Text(
              name,
              maxLines: 1,
              softWrap: false,
              style: _kName.copyWith(
                color: ink,
                decoration: isCancelled ? TextDecoration.lineThrough : null,
                decorationColor: ink,
                decorationThickness: 1.6,
              ),
            ),
          ],
        ],
      ),
    );
    if (!isLost) return bar;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(_kRadius),
      ),
      child: Opacity(opacity: kLostOpacity, child: bar),
    );
  }
}
