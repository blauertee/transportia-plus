import 'package:flutter/widgets.dart';

import '../../theme/app_colors.dart';
import '../../theme/journey_metrics.dart';
import '../../theme/text_formats.dart';
import '../../theme/ui_icons.dart';
import 'line/line_columns.dart';
import 'line/line_row.dart';
import 'line/line_taps.dart';

/// Makes a trip longer at one of its ends: [hint] says when the journey found
/// has to get there, or may leave.
typedef TripEndAction = ({String hint, VoidCallback onTap});

/// Where this trip could be made longer, drawn as a step on the line that is
/// not there yet: before its start ("Plan to get here") or after its end
/// ("Plan to get further") (#126).
///
/// On the line rather than a link under a row, so which station it belongs
/// to is where it sits; a link at a ride's foot read as part of the ride.
/// Smaller and fainter than a station, with no time, so it does not read as
/// a leg of the trip.
class TripEndStep extends StatelessWidget {
  /// Above the trip's first station.
  const TripEndStep.before(this.action, {super.key, required this.columns})
    : label = 'Plan to get here',
      semanticLabel = 'Plan to get here: add where this trip starts from';

  /// Under the trip's end.
  const TripEndStep.after(this.action, {super.key, required this.columns})
    : label = 'Plan to get further',
      semanticLabel = 'Plan to get further: add where this trip goes on to';

  final TripEndAction action;
  final LineColumns columns;
  final String label;
  final String semanticLabel;

  /// The step's ring: smaller than a station's, so it reads as a maybe.
  static const double _ring = 20;
  static const double _plus = 12;
  static const double _fadedAlpha = 0.45;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final faded = accent.withValues(alpha: accent.a * _fadedAlpha);
    return Semantics(
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: action.onTap,
        child: LineRow(
          columns: columns,
          minHeight: kLineTarget,
          marks: [
            (
              x: columns.line,
              dy: 0,
              child: Container(
                width: _ring,
                height: _ring,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.white,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: faded,
                    width: JourneyMetrics.stroke,
                  ),
                ),
                child: Icon(UiIcons.add, size: _plus, color: faded),
              ),
            ),
          ],
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LineLink(label),
              Text(
                action.hint,
                style: TextFormats.caption.copyWith(color: AppColors.faint),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
