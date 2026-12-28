import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../theme/ui_icons.dart';
import '../../models/itinerary.dart';
import '../../theme/app_colors.dart';
import '../../theme/text_formats.dart';
import '../../utils/duration_formatter.dart';
import '../../utils/result_marks.dart';
import '../plan_letter_tag.dart';
import 'result_mark_icon.dart';

/// Above and below everything in the header.
const double _kPad = 5;

/// A line of text at the usual size, and what a line needs of its text's
/// size at a larger one.
const double _kLineHeight = 15;
const double _kLineToText = 1.3;

/// How large the plan labels are.
const double _kPlanSize = 14;

/// The icon of what marks the journey out, and the changes' own, with the
/// room between an icon and what follows it.
const double _kMarkIcon = 12;
const double _kChangesIcon = 10;
const double _kIconGap = 3;

/// What a column of the Mesh is headed by, a line each: how long the journey
/// takes, how many changes it has and the plan it is saved as.
///
/// The plan comes last, so that the row for it can come and go under the
/// other two without moving them. The selected column is underlined.
///
/// What marks the journey out among the others is drawn in the accent: the
/// stopwatch and the duration of the shortest, the flag of the first to
/// arrive, and the changes where they are the fewest. One too late for the
/// time asked for has the alarm clock, in the red of what goes wrong.
class JourneyColumnHeader extends StatelessWidget {
  const JourneyColumnHeader({
    super.key,
    required this.itinerary,
    required this.hasPlanRow,
    required this.isSelected,
    this.marks = const {},
    this.planLetter,
    this.isTooLate = false,
    this.trouble,
  });

  final Itinerary itinerary;

  /// Whether any column is a plan, and so all of them have a row for it.
  final bool hasPlanRow;
  final bool isSelected;
  final Set<ResultMark> marks;

  /// The plan the journey is saved as, '' for a trip saved on its own, null
  /// when it is not saved.
  final String? planLetter;

  /// Whether it gets in after the time asked for: marked where the flag of
  /// the first to arrive is, as both are about the arrival.
  final bool isTooLate;

  /// What is wrong with the journey, only read out: the graph under it shows
  /// where.
  final String? trouble;

  static const TextStyle _format = TextFormats.tiny;

  static double _lineHeight(TextScaler scaler) =>
      math.max(_kLineHeight, scaler.scale(_format.fontSize!) * _kLineToText);

  /// How tall it is without the row for the plan, and how much that adds.
  static double heightFor(TextScaler scaler) =>
      2 * _kPad + 2 * _lineHeight(scaler);
  static const double planRowHeight = 17;

  /// The room this header takes across, [widthOf] being how wide a text is
  /// in a format.
  double widthBy(double Function(String text, TextStyle format) widthOf) {
    double iconFor(ResultMark mark) =>
        marks.contains(mark) ? _kMarkIcon + _kIconGap : 0;
    return math.max(
      iconFor(ResultMark.shortest) +
          widthOf(formatDuration(itinerary.duration), _format),
      (isTooLate ? _kMarkIcon + _kIconGap : 0) +
          iconFor(ResultMark.earliest) +
          _kChangesIcon +
          _kIconGap +
          widthOf('${itinerary.transfers}', _format),
    );
  }

  @override
  Widget build(BuildContext context) {
    final line = _lineHeight(MediaQuery.textScalerOf(context));
    return Semantics(
      selected: isSelected,
      label: trouble,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: _kPad),
            child: Column(
              children: [
                SizedBox(height: line, child: _duration(context)),
                SizedBox(height: line, child: _changes(context)),
                if (hasPlanRow)
                  SizedBox(
                    height: planRowHeight,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: _plan(context),
                    ),
                  ),
              ],
            ),
          ),
          if (isSelected) _underline(context),
        ],
      ),
    );
  }

  Widget _underline(BuildContext context) => Container(
    width: 52,
    height: 3,
    decoration: BoxDecoration(
      color: AppColors.accentOf(context),
      borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
    ),
  );

  Widget? _plan(BuildContext context) => switch (planLetter) {
    null => null,
    '' => Icon(
      UiIcons.saved,
      size: _kPlanSize,
      color: AppColors.accentOf(context),
    ),
    final letter => PlanLetterTag(letter: letter, size: _kPlanSize),
  };

  Widget _duration(BuildContext context) => _row([
    if (marks.contains(ResultMark.shortest))
      const ResultMarkIcon(ResultMark.shortest, size: _kMarkIcon),
    _text(
      formatDuration(itinerary.duration),
      _colorOf(context, ResultMark.shortest),
    ),
  ]);

  Widget _changes(BuildContext context) {
    final color = _colorOf(context, ResultMark.fewestChanges);
    return _row([
      if (isTooLate)
        Icon(
          UiIcons.tooLate,
          size: _kMarkIcon,
          color: AppColors.tooLate,
          semanticLabel: 'Too late',
        ),
      if (marks.contains(ResultMark.earliest))
        const ResultMarkIcon(ResultMark.earliest, size: _kMarkIcon),
      Semantics(
        label: changesLabel(itinerary.transfers, marks),
        excludeSemantics: true,
        child: _row([
          Icon(UiIcons.changes, size: _kChangesIcon, color: color),
          _text('${itinerary.transfers}', color),
        ]),
      ),
    ]);
  }

  /// The colour of the value [mark] is about.
  Color _colorOf(BuildContext context, ResultMark mark) =>
      marks.contains(mark) ? AppColors.accentOf(context) : AppColors.black;

  Widget _row(List<Widget> children) => Row(
    mainAxisSize: MainAxisSize.min,
    mainAxisAlignment: MainAxisAlignment.center,
    spacing: _kIconGap,
    children: children,
  );

  Widget _text(String text, Color color) => Text(
    text,
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.visible,
    style: _format.copyWith(color: color),
  );
}
