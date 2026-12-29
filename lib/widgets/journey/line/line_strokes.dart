import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../models/itinerary.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/journey_metrics.dart';
import '../../../utils/journey_colors.dart';
import '../../../utils/journey_line.dart';

/// Three kinds of line, and no others: solid is riding, blocks are walking, and a
/// tube is the time there is until a ride leaves without you. How long a line is
/// says nothing about time; in a tube the walk takes its share of it.
/// What nobody rides any more is thin and faint.

/// What [ride] is drawn in: its line's colour; a bike or a car belongs to none.
Color rideInk(Leg ride, Color accent) =>
    legSpineColor(leg: ride, background: AppColors.white, accent: accent);

const double kLineWidth = 6;
const double kQuietLineWidth = 2;

const double _kTubeWidth = 11;
const double _kTubeEdge = 1.5;
const double _kTubeWash = 0.12;

/// Between a tube's edge and the walk in it.
const double _kTubeInset = 2.4;

/// A tube keeps clear of the rings at its ends.
const double _kTubeGap = 2;

/// A minute's walk still shows in an hour.
const double _kLeastWalk = 9;

/// Under this a block can't be told from the next, and stands for no minute.
const double _kLeastPitch = 3.6;

/// Above this a block looks like a ride.
const double _kLongestBlock = 9;

/// How much of its minute a block takes: by itself, and in a tube, where only a
/// cut parts it from the next.
const double _kBlockShare = 0.58;
const double _kMostCut = 2.5;
const double _kCutShare = 0.42;

/// The time until a ride leaves, as a tube down to it, and in it the walk
/// there: what stays empty is to spare.
void paintBudget(
  Canvas canvas,
  double x,
  double from,
  double to,
  Color color,
  LineStretch stretch,
) {
  final tube = paintTube(canvas, x, from + _kTubeGap, to - _kTubeGap, color);
  if (stretch.onFoot == 0) return;
  final share = stretch.there <= 0
      ? 1.0
      : (stretch.onFoot / stretch.there).clamp(0.0, 1.0);
  canvas
    ..save()
    ..clipRRect(tube.deflate(_kTubeInset));
  paintOnFoot(
    canvas,
    x,
    tube.top + _kTubeEdge,
    tube.top + math.max(_kLeastWalk, tube.height * share),
    stretch.onFoot,
    color,
    isInTube: true,
  );
  canvas.restore();
}

RRect paintTube(
  Canvas canvas,
  double x,
  double top,
  double bottom,
  Color color,
) {
  final tube = RRect.fromLTRBR(
    x - _kTubeWidth / 2,
    top,
    x + _kTubeWidth / 2,
    math.max(top + _kTubeWidth, bottom),
    const Radius.circular(_kTubeWidth / 2),
  );
  canvas
    ..drawRRect(tube, Paint()..color = AppColors.white)
    ..drawRRect(
      tube,
      Paint()..color = color.withValues(alpha: color.a * _kTubeWash),
    )
    ..drawRRect(
      tube.deflate(_kTubeEdge / 2),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = _kTubeEdge,
    );
  return tube;
}

/// On foot: a block for every one of [minutes] there is room for, across the
/// line like a crossing.
void paintOnFoot(
  Canvas canvas,
  double x,
  double from,
  double to,
  int minutes,
  Color color, {
  bool isInTube = false,
}) {
  if (to <= from) return;
  final fitting = ((to - from) / _kLeastPitch).floor();
  final count = math.max(1, math.min(minutes, fitting));
  final pitch = (to - from) / count;
  final block = isInTube
      ? pitch - math.min(_kMostCut, pitch * _kCutShare)
      : math.min(_kLongestBlock, pitch * _kBlockShare);
  final paint = Paint()..color = color;
  for (var i = 0; i < count; i++) {
    final top = from + pitch * i + (pitch - block) / 2;
    canvas.drawRRect(
      RRect.fromLTRBR(
        x - kLineWidth / 2,
        top,
        x + kLineWidth / 2,
        top + block,
        const Radius.circular(1),
      ),
      paint,
    );
  }
}

void paintSolid(
  Canvas canvas,
  double x,
  double from,
  double to,
  Color color,
  double width,
) {
  if (to <= from) return;
  canvas.drawLine(
    Offset(x, from),
    Offset(x, to),
    Paint()
      ..color = color
      ..strokeWidth = width,
  );
}

/// Dashes along [path]: another way, or a walk on a stretch that is lost.
void paintDashes(Canvas canvas, Path path, Color color) {
  const step = JourneyMetrics.dash + JourneyMetrics.dashGap;
  final pen = Paint()
    ..color = color
    ..strokeWidth = kQuietLineWidth
    ..strokeCap = StrokeCap.round
    ..style = PaintingStyle.stroke;
  for (final metric in path.computeMetrics()) {
    for (var at = 1.0; at < metric.length - 1; at += step) {
      final to = math.min(at + JourneyMetrics.dash, metric.length);
      canvas.drawPath(metric.extractPath(at, to), pen);
    }
  }
}

/// A place on a stretch that is lost.
void paintQuietStop(Canvas canvas, Offset at, Color color) => canvas
  ..drawCircle(at, 4.5, Paint()..color = AppColors.white)
  ..drawCircle(
    at,
    3.2,
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8,
  );

/// Where the clock is, as on the Mesh.
void paintNow(Canvas canvas, Offset at, Color accent) => canvas
  ..drawCircle(at, kNowDotRadius + 2, Paint()..color = AppColors.white)
  ..drawCircle(at, kNowDotRadius, Paint()..color = accent);

const double kNowDotRadius = 5;
