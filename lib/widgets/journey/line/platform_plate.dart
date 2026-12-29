import 'package:flutter/widgets.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/text_formats.dart';
import '../../route_badge_pill.dart';

/// A platform, drawn by what happens there: on a plate like the station's own
/// sign where a ride leaves, and as plain quiet text where one gets in or only
/// calls. Whether it is known changes nothing about that: a dash then stands in
/// the place of its number.
class PlatformPlate extends StatelessWidget {
  /// Where a ride leaves: filled for the next one, fainter once it is over.
  const PlatformPlate(
    this.track, {
    super.key,
    this.part,
    this.isAwaited = true,
    this.isNext = false,
    this.isBehind = false,
  }) : _isPlain = false;

  /// Where a ride gets in, or calls on the way.
  const PlatformPlate.quiet(this.track, {super.key})
    : part = null,
      isAwaited = true,
      isNext = false,
      isBehind = false,
      _isPlain = true;

  final String? track;

  /// The part of the station it is in, which the rider has to find first:
  /// "Tram/Bus".
  final String? part;

  /// Whether a track nobody knows is told by a dash; else [part] stands alone.
  final bool isAwaited;
  final bool isNext;

  /// The ride has left, or nobody gets to it any more.
  final bool isBehind;
  final bool _isPlain;

  /// Read out in the place of the dash.
  static const String unknownWords = 'Track not known yet';

  static const double _inkAlpha = 0.85;
  static const double _edgeAlpha = 0.25;
  static const double _edgeAlphaBehind = 0.12;

  @override
  Widget build(BuildContext context) {
    final track = this.track;
    final text = [
      ?part,
      if (isAwaited || track != null) 'Track ${track ?? '–'}',
    ].join(' · ');
    final spoken = [?part, if (isAwaited) unknownWords].join(', ');
    Widget words(TextStyle format, Color color) => Text(
      text,
      semanticsLabel: track == null ? spoken : null,
      maxLines: 1,
      softWrap: false,
      style: format.copyWith(color: color),
    );
    if (_isPlain) return words(TextFormats.footnote, AppColors.faint);
    final ink = AppColors.black.withValues(alpha: _inkAlpha);
    final edge = isBehind ? _edgeAlphaBehind : _edgeAlpha;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isNext ? ink : null,
        borderRadius: BorderRadius.circular(RouteBadgePill.cornerRadius),
        border: isNext
            ? null
            : Border.all(color: AppColors.black.withValues(alpha: edge)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        child: words(
          TextFormats.bodyMedium,
          isNext
              ? AppColors.white
              : isBehind
              ? AppColors.faint
              : ink,
        ),
      ),
    );
  }
}
