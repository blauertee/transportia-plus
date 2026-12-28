import 'package:flutter/widgets.dart';

import '../../../models/itinerary.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/readable_text_scaler.dart';
import '../../../utils/journey_line.dart';
import '../../../utils/line_branches.dart';
import '../trip_end_step.dart';
import 'line_columns.dart';
import 'line_layout.dart';
import 'line_painter.dart';
import 'line_rows.dart';
import 'line_taps.dart';

/// A journey as one drawn line, with its places and rides beside it.
///
/// Its rows are built all at once, not as they scroll into view: how long a
/// stretch is drawn depends on every other one.
class JourneyLineView extends StatefulWidget {
  const JourneyLineView(
    this.line, {
    super.key,
    this.openRide,
    this.branches = const [],
    this.hasPlans = false,
    this.earlier,
    this.further,
    required this.onTap,
    this.onBackup,
    this.onOtherWays,
    this.onSwitch,
    this.onBackSign,
    required this.onStop,
    required this.onConnectionInfo,
  });

  final JourneyLine line;

  /// The step of the ride whose stops show.
  final int? openRide;

  /// The other ways there are, each where it leaves this one.
  final List<LineBranch> branches;

  /// The trip has other plans: the words then stand the same on each of them,
  /// whether another leaves from the one on screen or not.
  final bool hasPlans;

  /// Makes the trip longer at its start, or past its end; null where it can't
  /// be.
  final TripEndAction? earlier;
  final TripEndAction? further;

  final ValueChanged<LineTap> onTap;

  /// Plans a backup from the change at a step; null where none can be saved.
  final ValueChanged<int>? onBackup;

  /// Finds other ways where nothing carries on, and what that is called; null
  /// where there is nothing to search.
  final ({String label, VoidCallback onTap})? onOtherWays;

  /// Shows another way in the place of this one.
  final ValueChanged<LineBranch>? onSwitch;

  /// Says what the sign of a way back on to a train means.
  final ValueChanged<LineBranch>? onBackSign;
  final void Function(Leg ride, IntermediateStop stop) onStop;
  final ValueChanged<Leg> onConnectionInfo;

  @override
  State<JourneyLineView> createState() => JourneyLineViewState();
}

class JourneyLineViewState extends State<JourneyLineView> {
  final GlobalKey _layout = GlobalKey();

  RenderLineLayout get _render =>
      _layout.currentContext!.findRenderObject()! as RenderLineLayout;

  int? get _backupAt => widget.onBackup == null
      ? null
      : widget.line.backupAt({
          // Where the way on leaves nobody needs a backup.
          ?widget.line.fork,
          for (final branch in widget.branches)
            if (branch.isWorking) branch.from,
        });

  LineColumns get _columns => LineColumns.of(
    context,
    hasSigns:
        widget.hasPlans && widget.line.wayOn == null ||
        widget.branches.isNotEmpty ||
        _backupAt != null,
    hasWayOn: widget.line.wayOn != null,
  );

  /// Where the ring of [step] is on the screen; null before the first layout.
  double? topOf(int step) {
    if (_layout.currentContext == null) return null;
    final row = _render.rows[StepMark(step)];
    return row == null ? null : _render.localToGlobal(row.topLeft).dy;
  }

  /// Where the row of [branch] is on the screen; null where it has none.
  double? topOfBranch(LineBranch branch) {
    if (_layout.currentContext == null) return null;
    final row = _render.rows[BranchMark(widget.branches.indexOf(branch))];
    return row == null ? null : _render.localToGlobal(row.topLeft).dy;
  }

  /// Where a finger may land, for tests.
  @visibleForTesting
  List<LineTap> get taps => lineTapsOf(widget.line, _columns, _render);

  void _tapAt(Offset at) {
    final tap = lineTapAt(lineTapsOf(widget.line, _columns, _render), at);
    if (tap != null) widget.onTap(tap);
  }

  @override
  Widget build(BuildContext context) {
    final columns = _columns;
    final backupAt = _backupAt;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // Each row says itself what a tap on it does.
      excludeFromSemantics: true,
      onTapUp: (details) => _tapAt(details.localPosition),
      child: LineLayout(
        key: _layout,
        painter: JourneyLinePainter(
          line: widget.line,
          columns: columns,
          accent: AppColors.accentOf(context),
          branches: widget.branches,
          backupAt: backupAt,
          openRide: widget.openRide,
          textStyle: DefaultTextStyle.of(context).style,
          textScaler: MediaQuery.textScalerOf(context),
        ),
        children: LineRows(
          line: widget.line,
          columns: columns,
          isStacked: isTextLarge(context),
          accent: AppColors.accentOf(context),
          openRide: widget.openRide,
          branches: widget.branches,
          earlier: widget.earlier,
          further: widget.further,
          backupAt: backupAt,
          onTap: widget.onTap,
          onBackup: widget.onBackup,
          onOtherWays: widget.onOtherWays,
          onSwitch: widget.onSwitch,
          onBackSign: widget.onBackSign,
          onStop: widget.onStop,
          onConnectionInfo: widget.onConnectionInfo,
        ).build(),
      ),
    );
  }
}
