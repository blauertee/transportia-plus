import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../models/itinerary.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text.dart';
import '../../../theme/text_formats.dart';
import '../../../utils/color_utils.dart';
import '../../../utils/line_words.dart';
import '../../../utils/station_names.dart';
import '../../../utils/walk_target.dart';
import '../../route_badge_pill.dart';

/// How wide [text] is on one line, as [style] is drawn here.
double _widthOf(BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// A place's name, in the app's short form ("Berlin Hbf") where all of it takes
/// more than a line.
class PlaceName extends StatelessWidget {
  const PlaceName(
    this.name, {
    super.key,
    required this.style,
    this.besides = const {},
  });

  final String name;
  final TextStyle style;

  /// The short names of the places next to it on the line, which this one's
  /// can't be as well: "Alexanderplatz" and "S+U Alexanderplatz Bhf" are two.
  final Set<String> besides;

  /// From all of it to the shortest. A bracket that says which of a town's
  /// stations it is ("Prague (Central Bus Station)") stays.
  static List<String> formsOf(String name, [Set<String> besides = const {}]) {
    final bare = stopInWords(name);
    if (bare == name && name.contains('(')) return [name];
    final short = shortStationName(bare);
    return [name, bare, if (!besides.contains(short)) short];
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final forms = formsOf(name, besides);
      final room = constraints.maxWidth;
      final form = forms.firstWhere(
        (form) => _widthOf(context, form, style) <= room,
        orElse: () => forms.last,
      );
      // A word cut in two is harder to read than a smaller one.
      final longest = form
          .split(' ')
          .map((word) => _widthOf(context, word, style))
          .reduce(math.max);
      final text = Text(form, style: style);
      if (longest <= room) return text;
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.topLeft,
        child: SizedBox(width: longest.ceilToDouble(), child: text),
      );
    },
  );
}

/// What a train is called, on its line's colour: what the rider looks for on
/// the board, so it is never cut.
class RideBadge extends StatelessWidget {
  const RideBadge(
    this.ride, {
    super.key,
    this.isLost = false,
    this.isSmall = false,
  });

  final Leg ride;

  /// Out of reach: grey, where a cancelled one is red and struck.
  final bool isLost;

  /// Not on the way shown, or on a part of it that is folded away.
  final bool isSmall;

  EdgeInsets get _padding => isSmall
      ? const EdgeInsets.symmetric(horizontal: 6, vertical: 2)
      : const EdgeInsets.symmetric(horizontal: 8, vertical: 4);

  TextStyle get _format =>
      isSmall ? TextFormats.captionMedium : TextFormats.calloutMedium;

  double widthIn(BuildContext context) =>
      _widthOf(context, rideLabel(ride), _format) + _padding.horizontal;

  @override
  Widget build(BuildContext context) {
    final label = rideLabel(ride);
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: ride.cancelled
          ? RouteBadgePill.cancelled(
              label: label,
              padding: _padding,
              format: _format,
            )
          : RouteBadgePill(
              label: label,
              background: isLost
                  ? AppColors.black.withValues(alpha: 0.08)
                  : lineColorOrAccent(context, ride.routeColor),
              foreground: isLost
                  ? AppColors.faint
                  : onLineColorOrAccent(ride.routeColor, ride.routeTextColor),
              padding: _padding,
              format: _format,
            ),
    );
  }
}

/// A ride's badge, and where it goes: on one line for as long as a short form
/// of that fits there, else under it in full. Which way it goes is never cut.
class RideHeading extends StatelessWidget {
  const RideHeading(
    this.ride, {
    super.key,
    this.isLost = false,
    this.isSmall = false,
  });

  final Leg ride;

  /// Out of reach: grey, where a cancelled one is red and struck.
  final bool isLost;

  /// On a part of the journey that is folded away.
  final bool isSmall;

  static const double _gap = 8;

  @override
  Widget build(BuildContext context) {
    final headsign = ride.headsign?.trim() ?? '';
    final badge = RideBadge(ride, isLost: isLost, isSmall: isSmall);
    if (headsign.isEmpty) return badge;
    final style = isLost ? AppText.bodyFaint : AppText.body;
    return LayoutBuilder(
      builder: (context, constraints) {
        final room = constraints.maxWidth - badge.widthIn(context) - _gap;
        final forms = PlaceName.formsOf(stopInWords(headsign));
        final fitting = forms
            .where((form) => _widthOf(context, form, style) <= room)
            .firstOrNull;
        return Wrap(
          spacing: _gap,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            badge,
            Text(fitting ?? forms.first, style: style),
          ],
        );
      },
    );
  }
}
