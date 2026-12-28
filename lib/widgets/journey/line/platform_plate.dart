import 'package:flutter/widgets.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/text_formats.dart';
import '../../route_badge_pill.dart';

/// The platform of a ride to take, on a plate like the station's own sign:
/// filled for the next one. Where nobody has said which it is there is no
/// plate, only a quiet word.
class PlatformPlate extends StatelessWidget {
  const PlatformPlate(this.track, {super.key, this.part, this.isNext = false})
    : _isPlain = false;

  /// Where a ride gets in, or left from.
  const PlatformPlate.quiet(this.track, {super.key, this.part})
    : isNext = false,
      _isPlain = true;

  final String? track;

  /// The part of the station it is in, which the rider has to find first:
  /// "Tram/Bus".
  final String? part;
  final bool isNext;
  final bool _isPlain;

  static const double _inkAlpha = 0.85;
  static const double _edgeAlpha = 0.25;

  @override
  Widget build(BuildContext context) {
    final track = this.track;
    final isUnknown = track == null && part == null;
    final text = [
      ?part,
      if (part == null || track != null) 'Track ${track ?? '–'}',
    ].join(' · ');
    if (isUnknown || _isPlain) {
      return Text(
        text,
        semanticsLabel: isUnknown ? 'Track not known yet' : null,
        maxLines: 1,
        softWrap: false,
        style: TextFormats.footnote.copyWith(color: AppColors.faint),
      );
    }
    final ink = AppColors.black.withValues(alpha: _inkAlpha);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isNext ? ink : null,
        borderRadius: BorderRadius.circular(RouteBadgePill.cornerRadius),
        border: isNext
            ? null
            : Border.all(color: AppColors.black.withValues(alpha: _edgeAlpha)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        child: Text(
          text,
          maxLines: 1,
          softWrap: false,
          style: TextFormats.bodyMedium.copyWith(
            color: isNext ? AppColors.white : ink,
          ),
        ),
      ),
    );
  }
}
