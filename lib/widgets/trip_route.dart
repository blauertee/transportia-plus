import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/app_colors.dart';

/// Where a trip goes, "Berlin Hbf → Leipzig Hbf", as the heading of a trip
/// in a list or the line under its name.
///
/// On one line where it fits; else the arrow starts the second one, so that
/// the destination is not in the middle of a line.
class TripRoute extends StatelessWidget {
  const TripRoute({
    super.key,
    required this.from,
    required this.to,
    required this.style,
  });

  final String from;
  final String to;

  /// The names'. Its size is the arrow's too.
  final TextStyle style;

  /// Set rather than the font's own, to centre the arrow on its line.
  static const double _lineHeight = 1.2;

  /// On either side of the arrow.
  static const double _gap = 5;

  static const int _maxLines = 2;

  @override
  Widget build(BuildContext context) {
    final size = style.fontSize!;
    final names = style.copyWith(height: _lineHeight);
    return Semantics(
      label: '$from to $to',
      excludeSemantics: true,
      child: Wrap(
        // Between them only: on a line of its own the arrow is at the edge.
        spacing: _gap,
        children: [
          Text(
            from,
            style: names,
            maxLines: _maxLines,
            overflow: TextOverflow.ellipsis,
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height:
                    MediaQuery.textScalerOf(context).scale(size) * _lineHeight,
                child: Padding(
                  padding: const EdgeInsets.only(right: _gap),
                  child: Icon(
                    LucideIcons.arrowRight,
                    size: size,
                    applyTextScaling: true,
                    color: AppColors.faint,
                  ),
                ),
              ),
              Flexible(
                child: Text(
                  to,
                  style: names,
                  maxLines: _maxLines,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
