import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/app_text.dart';
import '../../../theme/journey_metrics.dart';
import '../../../theme/text_formats.dart';
import '../../../theme/ui_icons.dart';
import '../../../utils/change_facts.dart';
import '../../../utils/color_utils.dart';
import '../../../utils/journey_colors.dart';
import '../../../utils/journey_line.dart';
import '../../../utils/leg_helper.dart';
import '../../../utils/line_words.dart';
import '../line/clock_text.dart';
import '../line/line_strokes.dart';
import '../line/ride_heading.dart';
import '../line/step_ring.dart';

/// A change as the itinerary draws it, larger, with what each part of it is:
/// the walk, and what stays to spare.
class ChangePicture extends StatelessWidget {
  const ChangePicture(this.facts, {super.key});

  final ChangeFacts facts;

  static const double _length = 124;
  static const double _column = 48;
  static const double _gap = 6;

  /// How much longer it gets with large text beside it.
  static const double _mostGrown = 2;

  bool get _isTooShort =>
      facts.look == ChangeLook.late || facts.look == ChangeLook.short;

  Color get _color => switch (facts.look) {
    ChangeLook.tight => AppColors.alertIcon,
    ChangeLook.short || ChangeLook.late => AppColors.destructive,
    _ => kStreetLegColor,
  };

  @override
  Widget build(BuildContext context) {
    final grown = MediaQuery.textScalerOf(
      context,
    ).scale(1).clamp(1.0, _mostGrown);
    final times = JourneyMetrics.timeColumnOf(context);
    final parts = facts.parts;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _end(context, facts.from, times, says: _arrives, ride: _arriving),
          SizedBox(
            height: _length * grown,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: times),
                SizedBox(
                  width: _column,
                  child: CustomPaint(
                    painter: _ChangePainter(facts, parts, _color),
                    child: facts.look == ChangeLook.late
                        ? Center(
                            child: StepRing.cross(color: AppColors.destructive),
                          )
                        : null,
                  ),
                ),
                Expanded(
                  child: CustomMultiChildLayout(
                    delegate: _PartsLayout([
                      for (final part in parts) (part.from + part.to) / 2,
                    ]),
                    children: [
                      for (final (i, part) in parts.indexed)
                        LayoutId(
                          id: i,
                          child: _partWords(
                            part,
                            isLast: i == parts.length - 1,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _end(
            context,
            facts.to,
            times,
            says: _leaves,
            ride: facts.to.ride == null ? null : _boarding,
          ),
          if (facts.note case final note?)
            Padding(
              padding: EdgeInsets.only(left: times + _column + _gap, top: 10),
              child: Text(
                note,
                semanticsLabel: spokenWords(note),
                style: AppText.footnote,
              ),
            ),
        ],
      ),
    );
  }

  Widget _partWords(ChangePart part, {required bool isLast}) => Padding(
    padding: const EdgeInsets.only(left: _gap),
    child: MergeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            part.text,
            semanticsLabel: spokenWords(part.text),
            style: _isTooShort && isLast
                ? TextFormats.subheadlineMedium.copyWith(
                    color: readableInk(_color),
                  )
                : TextFormats.subheadline.copyWith(color: AppColors.black),
          ),
          if (part.more case final more?)
            Text(
              more,
              semanticsLabel: spokenWords(more),
              style: AppText.footnote,
            ),
        ],
      ),
    ),
  );

  bool _isPast(LineStep step) => !step.starts.isAfter(facts.now);

  String get _arrives => facts.from.arriving == null
      ? 'set off'
      : _isPast(facts.from)
      ? 'got in'
      : 'gets in';

  String get _leaves => facts.to.ride == null
      ? 'you are there'
      : _isPast(facts.to)
      ? 'left'
      : 'leaves';

  Widget? get _arriving => switch (facts.from.arriving) {
    final ride? when ride.isRide => RideBadge(ride, isSmall: true),
    _ => null,
  };

  Widget? get _boarding => switch (facts.to.ride) {
    final ride? when ride.isRide => RideBadge(ride, isSmall: true),
    _ => null,
  };

  /// One end of it: when, its ring, and what happens then.
  Widget _end(
    BuildContext context,
    LineStep step,
    double times, {
    required String says,
    required Widget? ride,
  }) {
    final from = step == facts.to && step.ride != null
        ? facts.leavesFrom
        : null;
    return MergeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: JourneyMetrics.ring),
        child: Row(
          children: [
            SizedBox(
              width: times,
              child: Align(
                alignment: Alignment.centerRight,
                child: switch (step.time) {
                  final time? => Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      ClockText(time, hasZone: false),
                      ClockZone(time),
                    ],
                  ),
                  null => null,
                },
              ),
            ),
            SizedBox(
              width: _column,
              child: Center(child: _ringOf(context, step)),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(left: _gap),
                child: Wrap(
                  spacing: 7,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ?ride,
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: says),
                          if (from != null) ...[
                            const TextSpan(text: ' from '),
                            TextSpan(
                              text: from,
                              style: TextStyle(color: AppColors.black),
                            ),
                          ],
                        ],
                      ),
                      style: AppText.bodyMuted,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _ringOf(BuildContext context, LineStep step) {
    if (step.ride case final ride?) {
      return StepRing(
        icon: legIcon(ride),
        color: rideInk(ride, AppColors.accentOf(context)),
        onColor: onLineColorOrAccent(ride.routeColor, ride.routeTextColor),
        look: facts.look == ChangeLook.tight ? StepLook.atRisk : StepLook.ahead,
      );
    }
    final walk = step.walk;
    return StepRing(
      icon: switch (step.kind) {
        LineStepKind.finish => UiIcons.destination,
        LineStepKind.change ||
        LineStepKind.goOn when facts.boards == null => UiIcons.changes,
        _ when walk == null => UiIcons.origin,
        _ => legIcon(walk),
      },
      color: kStreetLegColor,
    );
  }
}

/// Each part's words beside its middle, and none over those before them.
class _PartsLayout extends MultiChildLayoutDelegate {
  _PartsLayout(this.middles);
  final List<double> middles;

  @override
  void performLayout(Size size) {
    final heights = [
      for (var i = 0; i < middles.length; i++)
        layoutChild(i, BoxConstraints(maxWidth: size.width)).height,
    ];
    var y = 0.0;
    for (final (i, middle) in middles.indexed) {
      final rest = heights.skip(i).reduce((a, b) => a + b);
      final beside = middle * size.height - heights[i] / 2;
      y = math.max(y, math.min(beside, size.height - rest));
      positionChild(i, Offset(0, y));
      y += heights[i];
    }
  }

  @override
  bool shouldRelayout(_PartsLayout old) => true;
}

/// The sign itself, by the strokes the page has it in, and a brace along each
/// part.
class _ChangePainter extends CustomPainter {
  const _ChangePainter(this.facts, this.parts, this.color);
  final ChangeFacts facts;
  final List<ChangePart> parts;
  final Color color;

  static const double _braceWidth = 4;
  static const double _braceStroke = 1.5;

  /// A brace keeps clear of the next.
  static const double _braceInset = 3;

  @override
  void paint(Canvas canvas, Size size) {
    if (facts.look == ChangeLook.late) return;
    final (x, height) = (size.width / 2, size.height);
    final LineStretch(:there, :onFoot) = facts.stretch;
    switch (facts.look) {
      case ChangeLook.walk:
        paintOnFoot(canvas, x, 1, height - 1, onFoot, color);
      case ChangeLook.short:
        paintTube(canvas, x, 2, height * there / onFoot, color);
        paintOnFoot(canvas, x, 3, height - 3, onFoot, color);
      default:
        paintBudget(canvas, x, 0, height, color, facts.stretch);
    }
    final pen = Paint()
      ..color = AppColors.black.withValues(alpha: 0.3)
      ..strokeWidth = _braceStroke
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final right = size.width - _braceWidth;
    for (final part in parts) {
      final top = part.from * height + _braceInset;
      final bottom = part.to * height - _braceInset;
      if (bottom <= top) continue;
      canvas.drawPath(
        Path()
          ..moveTo(right - _braceWidth, top)
          ..lineTo(right, top)
          ..lineTo(right, bottom)
          ..lineTo(right - _braceWidth, bottom),
        pen,
      );
    }
  }

  @override
  bool shouldRepaint(_ChangePainter old) => true;
}
