import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../models/itinerary.dart';
import '../../theme/app_colors.dart';
import '../../theme/readable_text_scaler.dart';
import '../../theme/text_formats.dart';
import '../../utils/color_utils.dart';
import '../../utils/journey_bars.dart';
import '../../utils/journey_colors.dart';
import '../../utils/leg_helper.dart';
import '../../utils/time_utils.dart';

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

/// How far a struck ride's colour stands out from the card. It is text
/// there, not a fill: a dark red line's name vanished on the dark theme.
const double _kStruckContrast = 4.5;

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

/// When a journey leaves or gets in, beside its bars: digits all one width,
/// so that times under each other line up. [isFaint] for one that says
/// nothing new; [isMissed] for an arrival that won't be made.
class JourneyTime extends StatelessWidget {
  const JourneyTime(
    this.time, {
    super.key,
    this.isFaint = false,
    this.isMissed = false,
  });

  final DateTime time;
  final bool isFaint;
  final bool isMissed;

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
    final color = AppColors.black.withValues(
      alpha: isFaint || isMissed ? 0.4 : 0.85,
    );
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
  const TimedJourneyBars({super.key, required this.itinerary});

  final Itinerary itinerary;

  @override
  Widget build(BuildContext context) {
    final departure = JourneyTime(itinerary.startTime);
    final arrival = JourneyTime(itinerary.endTime);
    final bars = JourneyBars(itinerary: itinerary);
    if (isTextLarge(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [departure, const Spacer(), arrival]),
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

String rideInWords(Leg ride) =>
    rideNameOf(ride) ?? getTransitModeName(ride.mode);

/// How one row of several stands out from the others.
class JourneyBarLook {
  const JourneyBarLook({
    this.strips = const {},
    this.struck,
    this.gone = const {},
  });

  /// What is drawn as a thin strip, by key ([journeyKeys]): what the row
  /// shares with the one it is compared to, or what the rider has skipped.
  /// A change on foot between two of these rides joins their strips up.
  final Set<String> strips;

  /// The ride the journey breaks at: an outline, its name struck through.
  final String? struck;

  /// What comes after it, which only the line runs on for.
  final Set<String> gone;
}

/// Bars where they were laid out, as one row.
class JourneyBarRow extends StatelessWidget {
  const JourneyBarRow({super.key, required this.bars, required this.height})
    : look = null;

  /// One of several rows on the same time axis, a thin line running behind
  /// its bars from the first to the last.
  const JourneyBarRow.compared({
    super.key,
    required this.bars,
    required this.height,
    required JourneyBarLook this.look,
  });

  final List<PlacedBar> bars;
  final double height;
  final JourneyBarLook? look;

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
                if (look != null) ...[_line(), ..._joins(look)],
                for (final placed in bars)
                  if (look == null || !look.gone.contains(placed.bar.key))
                    _placed(context, placed, look),
              ],
            ),
    );
  }

  Widget _line() => Positioned(
    // Its ends under the bars', which are round.
    left: bars.first.left + _kRadius / 2,
    width: math.max(0, bars.last.right - bars.first.left - _kRadius),
    top: (height - _kLineHeight) / 2,
    height: _kLineHeight,
    child: ColoredBox(color: kStreetLegColor.withValues(alpha: 0.6)),
  );

  /// The way on foot between two strips, joining them up: a stretch two
  /// plans share is one unbroken band, however tight its changes are.
  Iterable<Widget> _joins(JourneyBarLook look) sync* {
    for (var i = 1; i < bars.length; i++) {
      final before = bars[i - 1];
      final after = bars[i];
      final keys = [before.bar.key, after.bar.key];
      if (!keys.every(look.strips.contains)) continue;
      final isWalked =
          !before.bar.leg.isRide ||
          !after.bar.leg.isRide ||
          look.strips.contains(changeKey(keys.first, keys.last));
      if (!isWalked) continue;
      // Under the round ends of both.
      yield _strip(
        before.right - _kStripHeight / 2,
        after.left + _kStripHeight / 2,
        kStreetLegColor,
      );
    }
  }

  Widget _placed(BuildContext context, PlacedBar placed, JourneyBarLook? look) {
    final key = placed.bar.key;
    if (look != null && look.strips.contains(key)) {
      return _strip(
        placed.left,
        placed.right,
        _fillOf(context, placed.bar.leg),
      );
    }
    return Positioned(
      left: placed.left,
      width: placed.width,
      top: 0,
      height: height,
      child: _Bar(placed: placed, struck: look?.struck == key),
    );
  }

  Widget _strip(double left, double right, Color color) => Positioned(
    left: left,
    width: math.max(0, right - left),
    top: (height - _kStripHeight) / 2,
    height: _kStripHeight,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(_kStripHeight / 2),
      ),
    ),
  );
}

/// [leg]'s colour: its line's, or the accent for a line without one; a grey
/// for a street leg.
Color _fillOf(BuildContext context, Leg leg) => leg.isRide
    ? lineColor(leg.routeColor) ?? AppColors.accentOf(context)
    : kStreetLegColor;

class _Bar extends StatelessWidget {
  const _Bar({required this.placed, required this.struck});

  final PlacedBar placed;
  final bool struck;

  @override
  Widget build(BuildContext context) {
    final leg = placed.bar.leg;
    final fill = _fillOf(context, leg);
    final Color ink;
    final Color wash;
    if (!leg.isRide) {
      ink = AppColors.black.withValues(alpha: 0.65);
      wash = AppColors.black.withValues(alpha: 0.08);
    } else if (struck) {
      ink = ensureContrast(fill, AppColors.white, minRatio: _kStruckContrast);
      wash = ink.withValues(alpha: 0.06);
    } else {
      final routeColor = lineColor(leg.routeColor);
      ink = routeColor == null
          ? AppColors.onFill
          : onLineColor(routeColor, leg.routeTextColor);
      wash = fill;
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        // Over the card's own colour, so that the line behind the bars
        // doesn't show through a wash.
        color: Color.alphaBlend(wash, AppColors.white),
        borderRadius: BorderRadius.circular(_kRadius),
        border: struck ? Border.all(color: ink.withValues(alpha: 0.5)) : null,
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
                decoration: struck ? TextDecoration.lineThrough : null,
                decorationColor: ink,
                decorationThickness: 1.6,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
