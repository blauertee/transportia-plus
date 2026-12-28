import 'package:flutter/widgets.dart';

import '../../../models/itinerary.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/text_formats.dart';
import '../../../utils/journey_line.dart';
import '../../../utils/journey_progress.dart';
import '../../../utils/line_branches.dart';
import '../../../utils/place_clock.dart';
import '../../../utils/time_utils.dart';
import '../trip_end_step.dart';
import 'branch_row.dart';
import 'line_columns.dart';
import 'line_layout.dart';
import 'line_row.dart';
import 'line_strokes.dart' show rideInk;
import 'line_taps.dart';
import 'place_row.dart';
import 'plan_sign.dart';
import 'ride_facts_row.dart';
import 'ride_row.dart';
import 'step_ring.dart';
import 'stop_row.dart';
import 'way_on_row.dart';

/// Room for a finger on the name of a place right under a ride, or under what
/// is said about the way there.
const double _kNameRoom = 17;

/// Between a ride and the first of its stops.
const double _kStopsGap = 6;

/// Room for a change nobody makes: enough to see the walk run out of its time,
/// or for the line to stop.
const double _kMissedGap = 26;
const double _kNoTimeGap = 12;
const double _kCrossRow = 27;

/// The room a way takes to come back to the line it left, on top of its time.
const double _kComesBack = 32;

/// How far under a ring the cross stands where there was no time at all.
const double _kCrossDrop = 27;

/// The rows of a journey's line, in the order a rider goes through them.
class LineRows {
  const LineRows({
    required this.line,
    required this.columns,
    required this.isStacked,
    required this.accent,
    required this.openRide,
    required this.branches,
    required this.earlier,
    required this.further,
    required this.backupAt,
    required this.onTap,
    required this.onBackup,
    required this.onOtherWays,
    required this.onSwitch,
    required this.onBackSign,
    required this.onStop,
    required this.onConnectionInfo,
  });

  final JourneyLine line;
  final LineColumns columns;

  /// Large text leaves nothing room beside anything.
  final bool isStacked;
  final Color accent;
  final int? openRide;
  final List<LineBranch> branches;
  final TripEndAction? earlier;
  final TripEndAction? further;
  final int? backupAt;
  final ValueChanged<LineTap> onTap;
  final ValueChanged<int>? onBackup;

  /// Finds other ways where nothing carries on, and what that is called.
  final ({String label, VoidCallback onTap})? onOtherWays;
  final ValueChanged<LineBranch>? onSwitch;
  final ValueChanged<LineBranch>? onBackSign;
  final void Function(Leg ride, IntermediateStop stop) onStop;
  final ValueChanged<Leg> onConnectionInfo;

  List<Widget> build() {
    final rows = <Widget>[
      if (earlier case final earlier?)
        LineSlot(child: TripEndStep.before(earlier, columns: columns)),
      ..._branchesAt(0, isBefore: true),
      _Room(_kNameRoom),
    ];
    PlaceTime? last;
    for (final (i, step) in line.steps.indexed) {
      final isLost = line.isLost(i);
      if (!isLost) {
        final here = (at: step.starts, tz: step.tz);
        if (last != null && startsDay(here, before: last)) {
          rows.add(_day(last.at, here));
        }
        last = here;
      }
      if (i > 0) {
        final before = _branchesAt(i, isBefore: true);
        rows.addAll(before);
        if (before.isNotEmpty) rows.add(_Room(_kNameRoom, isExtra: true));
      }
      if (i == line.backAt) {
        rows.add(
          const LineSlot(
            mark: BackMark(),
            isExtra: true,
            share: 1,
            child: SizedBox(height: _kComesBack),
          ),
        );
      }
      if (i == line.lostFrom) rows.addAll(_break());
      rows.add(_step(i));
      if (i == openRide && !isLost) rows.addAll(_opened(step.ride!));
      if (i == _rideToBackUp) rows.add(_backup());
      if (i == line.lostRide && _isStuck) rows.addAll(_otherWays());
      rows.addAll(_branchesAt(i, isBefore: false));
      if (!isLost && (!step.isPlace || line.leadsElsewhere(i))) {
        rows.add(_Room(_kNameRoom));
      }
    }
    return [
      ...rows,
      if (further case final further?)
        LineSlot(child: TripEndStep.after(further, columns: columns)),
    ];
  }

  Widget _step(int i) {
    final step = line.steps[i];
    final isTold = !line.isLost(i);
    return LineSlot(
      mark: StepMark(i),
      startsStretch: isTold,
      minutes: isTold ? _minutesFrom(i) : null,
      child: step.kind == LineStepKind.goOn
          ? WayOnRow(line: line, step: i, columns: columns, onTap: onTap)
          : step.isPlace
          ? PlaceRow(
              line: line,
              step: i,
              columns: columns,
              isStacked: isStacked,
              onTap: onTap,
              extraMark: _crossUnder(i),
            )
          : RideRow(
              line: line,
              step: i,
              columns: columns,
              isStacked: isStacked,
              isOpen: i == openRide,
              onTap: onTap,
            ),
    );
  }

  /// Null where the rows between say how far it is to the next ring: along the
  /// stops of a ride, and past one nobody gets.
  double? _minutesFrom(int i) =>
      i == openRide ||
          line.isBreak(i) ||
          (line.steps[i].ride?.cancelled ?? false)
      ? null
      : line.stretchOf(i)?.minutes;

  /// The other ways that stand by step [i], as they leave.
  List<Widget> _branchesAt(int i, {required bool isBefore}) => [
    for (final (at, branch) in branches.indexed)
      if (branch.at == i && branch.isBefore == isBefore)
        LineSlot(
          mark: BranchMark(at),
          isExtra: true,
          child: BranchRow(
            branch: branch,
            now: line.now,
            columns: columns,
            onSwitch: () => onSwitch?.call(branch),
            onSign: () => onBackSign?.call(branch),
          ),
        ),
  ];

  // ------------------------------------------------------------- the break

  bool get _hasTimeAtBreak =>
      line.missedAt != null && line.missed!.spanMinutes > 0;

  Iterable<Widget> _break() => [
    if (line.showsAnyway && backupAt == line.lostFrom! - 1) _backup(),
    if (!_hasTimeAtBreak)
      _Room(_kNoTimeGap)
    else if (line.isFolded)
      _Room(_kMissedGap)
    else
      LineSlot(
        mark: const CrossMark(),
        child: LineRow(
          columns: columns,
          minHeight: _kCrossRow,
          marks: [(x: columns.line, dy: 0, child: _cross)],
          body: const SizedBox.shrink(),
        ),
      ),
  ];

  /// Right under the ring, where there was no time to draw the walk in.
  LineRowMark? _crossUnder(int i) =>
      line.isBreak(i) && line.missedAt != null && !_hasTimeAtBreak
      ? (x: columns.line, dy: _kCrossDrop, child: _cross)
      : null;

  Widget get _cross => Opacity(
    opacity: line.isBreakBehind ? kTravelledOpacity : 1,
    child: StepRing.cross(color: AppColors.destructive),
  );

  // ------------------------------------------------------------ an open ride

  Iterable<Widget> _opened(Leg ride) sync* {
    yield _Room(_kStopsGap);
    for (final stop in ride.intermediateStops) {
      yield LineSlot(
        child: StopRow(
          stop: stop,
          ride: ride,
          columns: columns,
          dot: StopDot(color: _dotColor(ride, stop)),
          onTap: stop.stopId == null ? null : () => onStop(ride, stop),
        ),
      );
    }
    yield LineSlot(
      child: RideFactsRow(
        ride: ride,
        columns: columns,
        onConnectionInfo: ride.isRide ? () => onConnectionInfo(ride) : null,
      ),
    );
  }

  Color _dotColor(Leg ride, IntermediateStop stop) {
    final color = rideInk(ride, accent);
    final isGone =
        ride.cancelled ||
        line.partOf(openRide!) == LinePart.told &&
            line.progress.hasPassed(stop.departure ?? stop.arrival);
    return isGone ? color.withValues(alpha: kTravelledOpacity) : color;
  }

  // --------------------------------------------------------------- a backup

  /// The ride a backup could take the place of, which its row stands under. On
  /// a journey shown past its break it stands at the change instead.
  int? get _rideToBackUp {
    final at = backupAt;
    if (at == null || line.isBreak(at)) return null;
    return line.rideAfter(at) ?? line.lostRide;
  }

  /// Whether nothing carries on from the change it stands at.
  bool get _isBackupNeeded => _isStuck && backupAt == line.lostFrom! - 1;
  bool get _isStuck => line.isFolded && line.wayOn == null;

  Iterable<Widget> _otherWays() => [
    if (onOtherWays case (:final label, :final onTap))
      LineSlot(
        child: Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          child: BesideLine(
            columns,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: LineRow(
                columns: columns,
                minHeight: kLineTarget,
                body: Align(
                  alignment: Alignment.centerLeft,
                  child: LineLink(
                    label,
                    format: backupAt == null
                        ? TextFormats.calloutMedium
                        : TextFormats.footnote,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
  ];

  Widget _backup() => LineSlot(
    mark: const BackupMark(),
    child: Semantics(
      button: true,
      label: 'Backup from here: other ways on from this change',
      excludeSemantics: true,
      child: BesideLine(
        columns,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onBackup?.call(backupAt!),
          child: LineRow(
            columns: columns,
            minHeight: kLineTarget,
            marks: [
              (
                x: columns.signs,
                dy: 0,
                child: PlanSign.add(isNeeded: _isBackupNeeded),
              ),
            ],
            body: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Backup from here',
                style:
                    (_isBackupNeeded
                            ? TextFormats.calloutMedium
                            : TextFormats.footnote)
                        .copyWith(color: accent),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  // --------------------------------------------------------------- midnight

  /// Where another day starts: the date and a rule, as far down the stretch as
  /// midnight is into it, by the clock of the place it leads to.
  Widget _day(DateTime from, PlaceTime to) {
    final midnight = momentOf(dayAt(to.at, tz: to.tz), tz: to.tz);
    final share =
        midnight.difference(from).inSeconds / to.at.difference(from).inSeconds;
    return LineSlot(
      share: share.clamp(0.0, 1.0),
      child: LineRow(
        columns: columns,
        minHeight: 24,
        body: Row(
          children: [
            Text(
              formatDate(to.at, tz: to.tz),
              style: TextFormats.footnoteMedium.copyWith(
                color: AppColors.black.withValues(alpha: 0.8),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: Container(height: 1, color: AppColors.hairline)),
          ],
        ),
      ),
    );
  }
}

/// Room between two rows.
class _Room extends LineSlot {
  _Room(double height, {super.isExtra})
    : super(child: SizedBox(height: height));
}
