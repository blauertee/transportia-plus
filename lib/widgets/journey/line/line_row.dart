import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/journey_metrics.dart';
import '../../../theme/text_formats.dart';
import '../../../theme/ui_icons.dart';
import '../../../utils/line_words.dart';
import 'clock_text.dart';
import 'line_columns.dart';
import 'line_taps.dart';

/// One line of a place's name, and of a ride's badge.
const double kLineNameHeight = 20;
const double kLineBadgeHeight = 28;

/// A mark beside a row's words: where that stands across, and how far under the
/// row's own middle.
typedef LineRowMark = ({double x, double dy, Widget child});

/// One row beside the line: a time, its marks, what it says and a platform. The
/// columns are the same on every row; see [LineColumns].
class LineRow extends StatelessWidget {
  const LineRow({
    super.key,
    required this.columns,
    required this.body,
    this.time,
    this.marks = const [],
    this.middle,
    this.footer,
    this.trailing,
    this.trailingHeight = kLineNameHeight,
    this.bodyTop = 0,
    this.minHeight = 0,
    this.spoken,
    this.tap,
    this.spokenTap,
    this.spokenHint,
    this.onSpokenTap,
  });

  final LineColumns columns;
  final Widget? time;
  final List<LineRowMark> marks;

  /// The height the marks, the time and the platform centre on; the row's own
  /// middle where null.
  final double? middle;
  final Widget body;

  /// Under the body and the platform both, over the whole width.
  final Widget? footer;
  final Widget? trailing;
  final double trailingHeight;
  final double bodyTop;
  final double minHeight;

  /// What a screen reader says for the row in the place of its parts: the line
  /// beside it can't be heard. The footer's buttons keep their own.
  final String? spoken;

  /// What a tap on its words does.
  final LineTap? tap;

  /// What a double tap does for whoever has it read out: [spokenHint] says so,
  /// and [onSpokenTap] does it.
  final LineTap? spokenTap;
  final String? spokenHint;
  final ValueChanged<LineTap>? onSpokenTap;

  @override
  Widget build(BuildContext context) {
    final spoken = this.spoken;
    final row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: minHeight),
      child: Stack(
        alignment: middle == null ? Alignment.centerLeft : Alignment.topLeft,
        children: [
          Padding(
            padding: EdgeInsets.only(
              left: columns.text,
              right: JourneyMetrics.screenPadding,
            ),
            child: _spot(_words()),
          ),
          if (time case final time?)
            Positioned(
              left: 0,
              width: columns.timesEnd + ClockText.dotRoom,
              top: 0,
              bottom: middle == null ? 0 : null,
              child: Align(
                alignment: middle == null
                    ? Alignment.centerRight
                    : Alignment.topRight,
                heightFactor: middle == null ? null : 1,
                child: _quiet(_centred(time, kLineNameHeight)),
              ),
            ),
          for (final (:x, :dy, :child) in marks)
            Positioned(
              left: x - kLineTarget / 2,
              width: kLineTarget,
              top: _markTop(dy),
              bottom: middle == null ? 0 : null,
              height: middle == null ? null : kLineTarget,
              child: Center(child: _quiet(child)),
            ),
        ],
      ),
    );
    if (spoken == null) return row;
    final tap = spokenTap;
    return Semantics(
      container: true,
      label: spokenWords(spoken),
      button: tap != null,
      onTapHint: tap == null ? null : spokenHint,
      onTap: tap == null ? null : () => onSpokenTap?.call(tap),
      child: row,
    );
  }

  double _markTop(double dy) =>
      middle == null ? 0 : middle! + dy - kLineTarget / 2;

  Widget _words() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _quiet(
        Row(
          crossAxisAlignment: middle == null
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(top: bodyTop),
                child: body,
              ),
            ),
            if (trailing case final trailing?)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: _centred(trailing, trailingHeight),
              ),
          ],
        ),
      ),
      ?footer,
    ],
  );

  Widget _quiet(Widget child) =>
      spoken == null ? child : ExcludeSemantics(child: child);

  Widget _spot(Widget child) => switch (tap) {
    final tap? => LineTapSpot(tap, child: child),
    null => child,
  };

  /// [child], [height] tall or more, on the row's middle.
  Widget _centred(Widget child, double height) {
    final middle = this.middle;
    if (middle == null) return Center(widthFactor: 1, child: child);
    return Padding(
      padding: EdgeInsets.only(top: math.max(0, middle - height / 2)),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: height),
        child: Center(widthFactor: 1, heightFactor: 1, child: child),
      ),
    );
  }
}

/// Words that do something, with a small icon after them.
class LineLink extends StatelessWidget {
  const LineLink(
    this.text, {
    super.key,
    this.icon = UiIcons.next,
    this.format = TextFormats.footnote,
  });

  final String text;
  final IconData icon;
  final TextStyle format;

  @override
  Widget build(BuildContext context) => TextWithIcon([
    (text, format.copyWith(color: AppColors.accentOf(context))),
  ], icon: icon);
}

/// Pieces of one text, each in its style, and a small icon after the last word:
/// the two never part at the end of a line.
class TextWithIcon extends StatelessWidget {
  const TextWithIcon(this.pieces, {super.key, required this.icon});

  final List<(String, TextStyle)> pieces;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final (text, style) = pieces.last;
    final cut = text.lastIndexOf(' ') + 1;
    return Text.rich(
      TextSpan(
        children: [
          for (final (text, style) in pieces.take(pieces.length - 1))
            TextSpan(text: text, style: style),
          TextSpan(text: text.substring(0, cut), style: style),
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    text.substring(cut),
                    style: style,
                    // The span itself is scaled with the text around it.
                    textScaler: TextScaler.noScaling,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(icon, size: 14, color: AppColors.accentOf(context)),
              ],
            ),
          ),
        ],
      ),
      semanticsLabel: spokenWords(
        [for (final (text, _) in pieces) text].join(),
      ),
    );
  }
}
