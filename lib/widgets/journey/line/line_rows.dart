import 'package:flutter/widgets.dart';

import '../../../models/itinerary.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/text_formats.dart';
import '../../../utils/journey_line.dart';
import '../../../utils/journey_progress.dart';
import '../../../utils/line_branches.dart';
import '../../../utils/line_words.dart';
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

/// Room for a finger on the name of the first place.
const double _kNameRoom = 17;

/// Under the last words of a step, down to the next: the same for every ride,
/// change and walk, however long it takes. The times say how long.
const double _kStepRoom = 32;

/// What a row has of that below its words already.
const double _kPlaceFoot = 5;
const double _kBranchFoot = 7;
const double _kDayFoot = 4;

/// The same for a row that is a finger's room high for one line of words. Large
/// text fills it.
const double _kLinkFoot = 15;
const double _kLinkFootLarge = 8;

/// Between a ride and the first of its stops.
const double _kStopsGap = 6;

/// Room for a change nobody makes: enough to see the walk run out of its time,
/// or for the line to stop.
const double _kMissedGap = 26;
const double _kNoTimeGap = 12;
const double _kCrossRow = 27;

/// The room a way takes to come back to the line it left.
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
    required this.backups,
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

  /// The changes a backup could be added at.
  final Set<int> backups;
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
          rows.addAll([_day(here), _Room(_kStepRoom - _kDayFoot)]);
        }
        last = here;
      }
      if (i > 0) {
        final before = _branchesAt(i, isBefore: true);
        rows.addAll(before);
        if (before.isNotEmpty) {
          rows.add(_Room(_kStepRoom - _kBranchFoot));
        }
      }
      if (i == line.backAt) {
        rows.add(
          const LineSlot(
            mark: BackMark(),
            child: SizedBox(height: _kComesBack),
          ),
        );
      }
      if (i == line.lostFrom) rows.addAll(_break());
      rows.add(_step(i));
      if (i == openRide && !isLost) {
        rows.add(_Room(_kStopsGap));
        for (final stop in step.ride!.intermediateStops) {
          if (stop.arrival ?? stop.departure case final at?) {
            final here = (at: at, tz: stop.tz);
            if (startsDay(here, before: last)) {
              // Large text fills the rows of the stops.
              final room = [if (isStacked) _Room(_kStopsGap)];
              rows.addAll([...room, _day(here), ...room]);
            }
            last = here;
          }
          rows.add(_stop(step.ride!, stop));
        }
        rows.add(_facts(step.ride!));
      }
      if (backups.contains(i)) rows.add(_backup(i));
      if (i == line.lostRide && _isStuck) rows.addAll(_otherWays());
      rows.addAll(_branchesAt(i, isBefore: false));
      if (_hasWayOnFrom(i)) rows.add(_Room(_kStepRoom - _footOf(i)));
    }
    return [
      ...rows,
      if (further case final further?)
        LineSlot(child: TripEndStep.after(further, columns: columns)),
    ];
  }

  Widget _step(int i) {
    final step = line.steps[i];
    return LineSlot(
      mark: StepMark(i),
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

  /// Whether there is anything between step [i] and the next: not on the
  /// platform a ride leaves from, and a break has rows of its own.
  bool _hasWayOnFrom(int i) {
    if (line.isLost(i)) return false;
    if (!line.steps[i].isPlace) return true;
    final stretch = line.stretchOf(i);
    return stretch != null &&
        !line.isBreak(i) &&
        (stretch.seconds > 0 || stretchWordsOf(line, i) != null);
  }

  /// What the last row under step [i] has below its words.
  double _footOf(int i) {
    if (branches.any((branch) => branch.at == i && !branch.isBefore)) {
      return _kBranchFoot;
    }
    if (i == openRide || backups.contains(i)) {
      return isStacked ? _kLinkFootLarge : _kLinkFoot;
    }
    return line.steps[i].isPlace ? _kPlaceFoot : 0;
  }

  /// The other ways that stand by step [i], as they leave.
  List<Widget> _branchesAt(int i, {required bool isBefore}) => [
    for (final (at, branch) in branches.indexed)
      if (branch.at == i && branch.isBefore == isBefore)
        LineSlot(
          mark: BranchMark(at),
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

  Widget _stop(Leg ride, IntermediateStop stop) => LineSlot(
    mark: _momentOf(stop),
    child: StopRow(
      stop: stop,
      ride: ride,
      columns: columns,
      dot: StopDot(color: _dotColor(ride, stop)),
      onTap: stop.stopId == null ? null : () => onStop(ride, stop),
    ),
  );

  Widget _facts(Leg ride) => LineSlot(
    child: RideFactsRow(
      ride: ride,
      columns: columns,
      onConnectionInfo: ride.isRide ? () => onConnectionInfo(ride) : null,
    ),
  );

  static MomentMark? _momentOf(IntermediateStop stop) {
    final from = stop.arrival ?? stop.departure;
    final to = stop.departure ?? stop.arrival;
    return from == null || to == null ? null : MomentMark(from, to);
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

  /// Whether nothing carries on from the change at [step].
  bool _isBackupNeeded(int step) => _isStuck && step == line.lostFrom! - 1;
  bool get _isStuck => line.isFolded && line.wayOn == null;

  Iterable<Widget> _otherWays() => [
    if (onOtherWays case (:final label, :final onTap))
      LineSlot(
        child: Semantics(
          button: true,
          label: label,
          onTap: onTap,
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
                    format: backups.contains(line.lostFrom! - 1)
                        ? TextFormats.footnote
                        : TextFormats.calloutMedium,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
  ];

  /// Right beneath the station the rider arrives at, as that is where it is
  /// searched from: not by the ride it could take the place of, which may leave
  /// from another one.
  Widget _backup(int step) {
    final isNeeded = _isBackupNeeded(step);
    final here = line.steps[step];
    return LineSlot(
      mark: BackupMark(step),
      child: Semantics(
        button: true,
        // There is one at each change, and the line that says which isn't heard.
        label: ['Backup from here', if (here.isNamed) here.name].join(', '),
        onTapHint: 'see other ways on from there',
        onTap: () => onBackup?.call(step),
        excludeSemantics: true,
        child: BesideLine(
          columns,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onBackup?.call(step),
            child: LineRow(
              columns: columns,
              minHeight: kLineTarget,
              marks: [
                (
                  x: columns.signs,
                  dy: 0,
                  child: PlanSign.add(isNeeded: isNeeded),
                ),
              ],
              body: Padding(
                // Large text takes two lines, and more than the row's least.
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Backup from here',
                  style:
                      (isNeeded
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
  }

  // --------------------------------------------------------------- midnight

  /// Where another day starts on the way to [there]: the date and a rule, by the
  /// clock of the place that is.
  Widget _day(PlaceTime there) {
    final midnight = momentOf(dayAt(there.at, tz: there.tz), tz: there.tz);
    return LineSlot(
      mark: MomentMark(midnight, midnight),
      child: LineRow(
        columns: columns,
        minHeight: 24,
        body: Row(
          children: [
            Text(
              formatDate(there.at, tz: there.tz),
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
  _Room(double height) : super(child: SizedBox(height: height));
}
