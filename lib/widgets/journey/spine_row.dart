import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../theme/journey_metrics.dart';
import 'spine_rail.dart';

/// One row of the search card's journey spine: a node on the rail, what it
/// says, and what stands at its right edge.
///
/// Anything that sits on the spine goes through here, so there is one place
/// where its edges are decided.
class SpineRow extends StatelessWidget {
  const SpineRow({
    super.key,
    required this.node,
    required this.body,
    this.meta,
    this.nodeCenter = JourneyMetrics.ring / 2,
    this.railColor,
    this.railDashed = false,
    this.railTopInset = 0,
    this.firstLineHeight = 20,
    this.onTap,
  });

  /// The ring that marks this row on the line.
  final Widget node;

  /// Where the node's centre sits, measured from the row's top. The body
  /// centres its first line on the same y, which is what makes a name look
  /// level with its own marker.
  final double nodeCenter;

  final Widget body;
  final Widget? meta;

  /// Null draws no line: the row is the end of the spine.
  final Color? railColor;
  final bool railDashed;

  /// A row carrying a ring insets the top by the ring's diameter, so the line
  /// begins under the node and the colour changes exactly there.
  final double railTopInset;

  /// Height of the first line of [body], used to centre it on [nodeCenter].
  ///
  /// Passed in rather than measured: laying the columns out against the text's
  /// real height would need an intrinsic pass, and the height of an expanding
  /// stage is mid-animation exactly when that would run. Callers give the line
  /// height of their own first line, which is why the styles on the spine
  /// set an explicit `height` instead of leaving it to the font.
  final double firstLineHeight;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textTop = math.max(0.0, nodeCenter - firstLineHeight / 2);
    final railColor = this.railColor;
    final row = Stack(
      children: [
        // Behind the content and stretched to it. Positioned rather than a
        // stretched Row child, because that would need an IntrinsicHeight and
        // the height of an expanding stage is mid-animation exactly when it
        // would be asked for.
        if (railColor != null)
          Positioned(
            left: 0,
            width: JourneyMetrics.gutter,
            top: 0,
            bottom: 0,
            child: SpineRail(
              color: railColor,
              dashed: railDashed,
              topInset: railTopInset,
            ),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: JourneyMetrics.gutter,
              height: nodeCenter * 2,
              child: Center(child: node),
            ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(
                  left: JourneyMetrics.gap,
                  top: textTop,
                ),
                child: body,
              ),
            ),
            if (meta case final meta?)
              Padding(
                padding: EdgeInsets.only(left: 8, top: textTop),
                child: meta,
              ),
          ],
        ),
      ],
    );

    if (onTap == null) return row;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: row,
    );
  }
}
