import 'package:flutter/widgets.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../theme/readable_text_scaler.dart';
import '../../theme/text_formats.dart';
import '../../theme/ui_icons.dart';
import '../../utils/journey_colors.dart';
import '../../utils/time_utils.dart';
import '../plan_letter_tag.dart';

/// What the one line over a journey warns of: its plan is broken, or a
/// change in it is at risk.
class JourneyHeadWarning {
  const JourneyHeadWarning.broken(this.message, {this.instead})
    : atRisk = false;

  const JourneyHeadWarning.atRisk(this.message, {this.instead}) : atRisk = true;

  /// "ICE 597 is cancelled", "Change at risk: Berlin Hbf". A place goes
  /// last, so a long name is cut and not what is wrong.
  final String message;
  final bool atRisk;

  /// The plan to go on with, and when it gets in.
  final ({String letter, DateTime arrives})? instead;
}

/// PROTOTYPE, not used by any screen yet: the one line that stays under the
/// plans' tabs while the itinerary scrolls. It is the same line at rest, so
/// nothing jumps in or out.
///
/// It says when the journey is and how long it takes or, when something is
/// wrong, what. A tap goes back to the top, where the rest is.
class JourneyHeadLine extends StatelessWidget {
  const JourneyHeadLine({
    super.key,
    this.times,
    required this.facts,
    this.warning,
    required this.onTap,
    required this.onShowMap,
  });

  /// When the journey leaves and gets in. Null under the plans' tabs, where
  /// the open plan's tab says it.
  final ({DateTime start, DateTime end})? times;

  /// The date, how long it takes, the changes: most important first. Those
  /// that don't fit are for the row under this one; see [factsThatFit].
  final List<String> facts;
  final JourneyHeadWarning? warning;
  final VoidCallback onTap;
  final VoidCallback onShowMap;

  /// The line's height at normal text, and the map button's width: a
  /// finger's worth.
  static const double _target = 44;
  static const double _mapIcon = 16;

  /// Sets the map icon on the same right edge as every leg's.
  static const double _right = _screenPadding - (_target - _mapIcon) / 2;
  static const double _screenPadding = 16;
  static const double _timesGap = 12;

  static String _join(Iterable<String> facts) => facts.join(' · ');

  static String _timesText(({DateTime start, DateTime end}) times) =>
      '${formatTime(times.start)} – ${formatTime(times.end)}';

  static double _widthOf(BuildContext context, String text, TextStyle style) {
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

  /// How many of [facts], from the first, the line has room for on this
  /// screen at this text size.
  static int factsThatFit(
    BuildContext context, {
    ({DateTime start, DateTime end})? times,
    required List<String> facts,
  }) {
    var room =
        MediaQuery.sizeOf(context).width - _screenPadding - _target - _right;
    if (times != null) {
      room -=
          _widthOf(context, _timesText(times), TextFormats.titleRegular) +
          _timesGap;
    }
    for (var count = facts.length; count > 0; count--) {
      final text = _join(facts.take(count));
      if (_widthOf(context, text, TextFormats.body) <= room) return count;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final warning = this.warning;
    return Padding(
      padding: EdgeInsets.only(
        // A warning is on a fill, on the edge of the tabs' fill above it.
        left: warning == null ? _screenPadding : 12,
        right: _right,
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: Semantics(
                button: true,
                hint: 'Back to the top',
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: _target),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    heightFactor: 1,
                    child: warning == null
                        ? _factsRow(context)
                        : _WarningRow(warning),
                  ),
                ),
              ),
            ),
          ),
          _mapButton(context),
        ],
      ),
    );
  }

  Widget _factsRow(BuildContext context) {
    final times = this.times;
    final fitting = factsThatFit(context, times: times, facts: facts);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        if (times != null) ...[
          Text(
            _timesText(times),
            style: TextFormats.titleRegular.copyWith(color: AppColors.black),
          ),
          const SizedBox(width: _timesGap),
        ],
        Expanded(
          child: Text(
            _join(facts.take(fitting)),
            maxLines: 1,
            style: AppText.body,
          ),
        ),
      ],
    );
  }

  Widget _mapButton(BuildContext context) => Semantics(
    button: true,
    label: 'Show the whole journey on the map',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onShowMap,
      child: SizedBox.square(
        dimension: _target,
        child: Icon(
          UiIcons.map,
          size: _mapIcon,
          color: AppColors.accentOf(context),
        ),
      ),
    ),
  );
}

/// The warning on its fill: the notice's icon and colours, what is wrong,
/// and at the end the plan to go on with and when it gets in.
class _WarningRow extends StatelessWidget {
  const _WarningRow(this.warning);

  final JourneyHeadWarning warning;

  @override
  Widget build(BuildContext context) {
    final tint = warning.atRisk ? AppColors.alertIcon : kMissedChangeColor;
    final instead = warning.instead;
    final large = isTextLarge(context);
    return Container(
      // Clear of the tabs above, and of the screen's top, where large text
      // makes it taller than the line.
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            warning.atRisk ? UiIcons.warning : UiIcons.problem,
            size: 18,
            color: tint,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              warning.message,
              // Large text may take a second line rather than lose what is
              // wrong.
              maxLines: large ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: TextFormats.footnote.copyWith(color: AppColors.black),
            ),
          ),
          if (instead != null) ...[
            const SizedBox(width: 8),
            PlanLetterTag(letter: instead.letter, size: 18),
            const SizedBox(width: 6),
            Text(
              // The time alone where the word would cut the message short.
              '${large ? '' : 'arr '}${formatTime(instead.arrives)}',
              semanticsLabel: 'arrives ${formatTime(instead.arrives)}',
              style: TextFormats.footnote.copyWith(color: AppColors.black),
            ),
          ],
        ],
      ),
    );
  }
}
