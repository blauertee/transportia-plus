import 'package:flutter/widgets.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../theme/text_formats.dart';
import '../../theme/ui_icons.dart';
import '../../utils/journey_colors.dart';
import '../../utils/time_utils.dart';

/// What the head of a journey warns of: its plan is broken, or a change in
/// it is at risk.
class JourneyHeadWarning {
  const JourneyHeadWarning.broken(this.message, {this.instead})
    : atRisk = false,
      longMessage = null;

  const JourneyHeadWarning.atRisk(
    this.message, {
    this.longMessage,
    this.instead,
  }) : atRisk = true;

  /// "ICE 597 is cancelled", "2m to change to Track 4".
  final String message;

  /// [message] with the station, for a screen wide enough.
  final String? longMessage;
  final bool atRisk;

  /// The plan to go on with, and when it gets in.
  final ({String letter, DateTime arrives})? instead;
}

/// PROTOTYPE, not used by any screen yet: what stays under the plans' tabs
/// while the itinerary scrolls. The summary is the same at rest and scrolled,
/// and with a warning under it.
///
/// A tap on the summary goes back to the top, one on the warning to where it
/// is about, one on its plan opens that plan.
class JourneyHeadLine extends StatelessWidget {
  const JourneyHeadLine({
    super.key,
    this.times,
    this.arrivalLost = false,
    required this.facts,
    this.warning,
    this.actions,
    required this.onTap,
    required this.onTapWarning,
    required this.onOpenInstead,
  });

  /// When the journey leaves and gets in. Null under the plans' tabs, where
  /// the open plan's tab says it.
  final ({DateTime start, DateTime end})? times;

  /// Strikes the end of [times].
  final bool arrivalLost;

  /// The date, how long it takes, the changes: most important first. Those
  /// that don't fit are for the row under this one; see [factsThatFit].
  final List<String> facts;
  final JourneyHeadWarning? warning;

  /// Map, Mesh and Save, [actionsWidth] wide, once the title bar they stand
  /// in has scrolled away. Null while it is there.
  final Widget? actions;
  final VoidCallback onTap;
  final VoidCallback onTapWarning;
  final VoidCallback onOpenInstead;

  /// Three buttons, a finger's width each.
  static const double actionsWidth = 3 * _target;

  static const double _target = 44;

  /// The summary over a warning, when it holds no buttons: the two share a
  /// finger's worth and more, and the summary is only read.
  static const double _slim = 28;
  static const double _screenPadding = 16;
  static const double _timesGap = 12;

  /// The no-break space keeps the dot off the start of a line.
  static String join(Iterable<String> facts) => facts.join(' · ');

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
    bool withActions = false,
  }) {
    var room = MediaQuery.sizeOf(context).width - 2 * _screenPadding;
    if (withActions) room -= actionsWidth;
    if (times != null) {
      room -=
          _widthOf(context, _timesText(times), TextFormats.titleRegular) +
          _timesGap;
    }
    for (var count = facts.length; count > 0; count--) {
      final text = join(facts.take(count));
      if (_widthOf(context, text, TextFormats.body) <= room) return count;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final warning = this.warning;
    final actions = this.actions;
    final slim = warning != null && actions == null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: Semantics(
                  button: true,
                  hint: 'Back to the top',
                  child: Container(
                    constraints: BoxConstraints(
                      minHeight: slim ? _slim : _target,
                    ),
                    padding: EdgeInsets.only(
                      left: _screenPadding,
                      right: actions == null ? _screenPadding : 0,
                    ),
                    alignment: Alignment.centerLeft,
                    child: _summary(context),
                  ),
                ),
              ),
            ),
            // The icons' own edge is the screen padding's.
            if (actions != null)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: SizedBox(width: actionsWidth, child: actions),
              ),
          ],
        ),
        if (warning != null)
          _WarningRow(
            warning,
            onTap: onTapWarning,
            onOpenInstead: onOpenInstead,
          ),
      ],
    );
  }

  Widget _summary(BuildContext context) {
    final times = this.times;
    final fitting = factsThatFit(
      context,
      times: times,
      facts: facts,
      withActions: actions != null,
    );
    final figures = TextFormats.titleRegular.copyWith(color: AppColors.black);
    final lost = AppColors.black.withValues(alpha: 0.45);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        if (times != null) ...[
          Text.rich(
            TextSpan(
              text: '${formatTime(times.start)} – ',
              children: [
                TextSpan(
                  text: formatTime(times.end),
                  style: arrivalLost
                      ? TextStyle(
                          color: lost,
                          decoration: TextDecoration.lineThrough,
                          decorationColor: lost,
                        )
                      : null,
                ),
              ],
            ),
            style: figures,
          ),
          const SizedBox(width: _timesGap),
        ],
        Expanded(
          child: Text(
            join(facts.take(fitting)),
            maxLines: 1,
            style: AppText.body,
          ),
        ),
      ],
    );
  }
}

/// The warning on its fill: the notice's icon and colours, what is wrong,
/// and at the end the plan to go on with.
class _WarningRow extends StatelessWidget {
  const _WarningRow(
    this.warning, {
    required this.onTap,
    required this.onOpenInstead,
  });

  final JourneyHeadWarning warning;
  final VoidCallback onTap;
  final VoidCallback onOpenInstead;

  static const double _margin = 12;
  static const double _padding = 10;
  static const double _icon = 18;
  static const double _gap = 8;
  static const double _chevron = 16;

  static final TextStyle _style = TextFormats.footnote;

  /// The longest wording that fits beside the plan on one line; else the
  /// shortest, which may take two.
  (String, String) _wording(BuildContext context) {
    final instead = warning.instead;
    final plan = instead == null ? '' : 'Plan ${instead.letter}';
    final arrives = instead == null ? '' : formatTime(instead.arrives);
    // Of a broken plan the summary says when the other one gets in.
    final besides = instead == null
        ? ''
        : warning.atRisk
        ? '$plan arr $arrives'
        : 'Open $plan';
    final room =
        MediaQuery.sizeOf(context).width -
        2 * _margin -
        4 * _padding -
        _icon -
        _gap -
        _chevron;
    for (final message in [?warning.longMessage, warning.message]) {
      final width =
          JourneyHeadLine._widthOf(context, message, _style) +
          JourneyHeadLine._widthOf(context, besides, _style);
      if (width <= room) return (message, besides);
    }
    // Two lines each: large text leaves the summary no room for it either.
    return (warning.message, instead == null ? '' : '$plan\n$arrives');
  }

  @override
  Widget build(BuildContext context) {
    final tint = warning.atRisk ? AppColors.alertIcon : kMissedChangeColor;
    final (message, plan) = _wording(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(_margin, 0, _margin, 4),
      constraints: const BoxConstraints(minHeight: JourneyHeadLine._target),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: Semantics(
                button: true,
                hint: 'Show where',
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(_padding, 9, _padding, 9),
                  child: _message(message, tint),
                ),
              ),
            ),
          ),
          if (warning.instead != null) _instead(context, plan),
        ],
      ),
    );
  }

  Widget _message(String message, Color tint) => Row(
    children: [
      Icon(
        warning.atRisk ? UiIcons.warning : UiIcons.problem,
        size: _icon,
        color: tint,
      ),
      const SizedBox(width: _gap),
      Expanded(
        child: Text(
          message,
          // Large text may take a second line rather than lose what is
          // wrong.
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: _style.copyWith(color: AppColors.black),
        ),
      ),
    ],
  );

  Widget _instead(BuildContext context, String plan) {
    final accent = AppColors.accentOf(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onOpenInstead,
      child: Semantics(
        button: true,
        child: Container(
          constraints: const BoxConstraints(minHeight: JourneyHeadLine._target),
          padding: const EdgeInsets.only(left: _padding, right: _padding),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(plan, style: _style.copyWith(color: accent)),
              const SizedBox(width: 2),
              Icon(UiIcons.next, size: 14, color: accent),
            ],
          ),
        ),
      ),
    );
  }
}
