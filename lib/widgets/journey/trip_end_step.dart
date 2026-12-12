import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../theme/app_colors.dart';
import '../../theme/journey_metrics.dart';
import 'spine_row.dart';

/// Where this trip could be made longer, drawn as a step on the line that is
/// not there yet: before its start ("Plan to get here") or after its end
/// ("Plan to get further"), joined to that end by a dashed line (#126).
///
/// On the line rather than a link under a row, so which station it belongs
/// to is where it sits; a link at a ride's foot read as part of the ride.
/// Smaller and fainter than a station, with no time, so it does not read as
/// a leg of the trip.
class TripEndStep extends StatelessWidget {
  /// Above the trip's first station, its line leading down into it.
  const TripEndStep.before({super.key, required this.hint, required this.onTap})
    : label = 'Plan to get here',
      semanticLabel = 'Plan to get here: add where this trip starts from',
      _before = true;

  /// Under the trip's end, its line coming down from it.
  const TripEndStep.after({super.key, required this.hint, required this.onTap})
    : label = 'Plan to get further',
      semanticLabel = 'Plan to get further: add where this trip goes on to',
      _before = false;

  final String label;

  /// When the journey found has to get there, or may leave.
  final String hint;
  final String semanticLabel;
  final VoidCallback onTap;
  final bool _before;

  /// The step's ring: smaller than a station's, so it reads as a maybe.
  static const double _ring = 20;

  /// The dashed line from the trip's end, above the ring on a step after it.
  static const double _lineAbove = 12;

  /// The ring's centre is also the label's: [_labelHeight] centres on it.
  static const double _labelHeight = 18;

  /// The faint colour of something not planned yet, for the ring and its
  /// line. Also what [FinishLegCard] draws its line on to a step in.
  static Color fadedOf(BuildContext context) {
    final accent = AppColors.accentOf(context);
    return accent.withValues(alpha: accent.a * 0.45);
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final faded = fadedOf(context);
    return Semantics(
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: SpineRow(
        node: Container(
          width: _ring,
          height: _ring,
          decoration: BoxDecoration(
            color: AppColors.white,
            shape: BoxShape.circle,
            border: Border.all(color: faded, width: JourneyMetrics.stroke),
          ),
          alignment: Alignment.center,
          child: Icon(LucideIcons.plus, size: 12, color: faded),
        ),
        nodeCenter: _ring / 2,
        firstLineHeight: _labelHeight,
        // Before the start the line runs down from the ring into the first
        // station; after the end it comes down from the end into the ring.
        railColor: _before ? faded : null,
        railDashed: true,
        railTopInset: _ring,
        aboveAnchor: _before ? 0 : _lineAbove,
        railAboveColor: _before ? null : faded,
        railAboveDashed: true,
        onTap: onTap,
        body: Padding(
          padding: EdgeInsets.only(bottom: _before ? 16 : 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      // As big as the other links on the line.
                      style: TextStyle(
                        fontSize: 13,
                        height: _labelHeight / 13,
                        fontWeight: FontWeight.w600,
                        color: accent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(LucideIcons.chevronRight, size: 14, color: accent),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                hint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.black.withValues(alpha: 0.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
