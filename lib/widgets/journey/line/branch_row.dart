import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/app_text.dart';
import '../../../theme/readable_text_scaler.dart';
import '../../../theme/ui_icons.dart';
import '../../../utils/line_branches.dart';
import '../../../utils/line_words.dart';
import '../../../utils/reported_time.dart';
import '../../../utils/station_names.dart';
import '../../../utils/time_utils.dart';
import '../../time_text.dart';
import 'back_icon.dart';
import 'clock_text.dart';
import 'line_columns.dart';
import 'line_row.dart';
import 'line_taps.dart';
import 'plan_sign.dart';
import 'ride_heading.dart';

/// What a tap that swaps the way shown is called, wherever it stands. It leads
/// off this screen, so an arrow to the side goes with it.
const String kSwitchWord = 'Switch';

/// The same for a plan nobody can take any more: it can only be looked at.
const String kShowWord = 'Show';

/// Another way: what to board for it and when, and under that what comes of it:
/// the later train of this way it gets back on, or when it is there.
class BranchRow extends StatefulWidget {
  const BranchRow({
    super.key,
    required this.branch,
    required this.now,
    required this.columns,
    required this.onSwitch,
    required this.onSign,
  });

  final LineBranch branch;
  final DateTime now;
  final LineColumns columns;

  /// Shows this way in the place of the one there is.
  final VoidCallback onSwitch;

  /// Says what the sign of a way back on to a train means.
  final VoidCallback onSign;

  @override
  State<BranchRow> createState() => _BranchRowState();
}

class _BranchRowState extends State<BranchRow> {
  /// On the sign of a way back, which has a tap of its own.
  final GlobalKey _back = GlobalKey();

  static const double _middle = kLineTarget / 2;

  LineBranch get branch => widget.branch;
  LineColumns get columns => widget.columns;

  bool get _isLost => !branch.isWorking;
  String? get _letter => branch.plan?.letter;

  ReportedTime get _time => ReportedTime.from(
    branch.ride.startTime,
    branch.ride.scheduledStartTime,
    isLive: branch.ride.realTime,
    tz: branch.ride.from.tz,
  )!;

  /// A finger's room around that sign, and none outside this row.
  Rect? _aroundBack() {
    final sign = _back.currentContext?.findRenderObject() as RenderBox?;
    final row = context.findRenderObject() as RenderBox?;
    if (sign == null || row == null) return null;
    final center = sign.localToGlobal(
      sign.size.center(Offset.zero),
      ancestor: row,
    );
    final around = Rect.fromCenter(
      center: center,
      width: kLineTarget,
      height: kLineTarget,
    );
    final over = math.max(0.0, around.bottom - row.size.height);
    return around.translate(0, -over);
  }

  void _tapped(TapUpDetails details) {
    final isOnSign = _aroundBack()?.contains(details.localPosition) ?? false;
    isOnSign ? widget.onSign() : widget.onSwitch();
  }

  @override
  Widget build(BuildContext context) {
    final isStacked = isTextLarge(context);
    final link = ExcludeSemantics(
      child: LineLink(_isLost ? kShowWord : kSwitchWord),
    );
    return Semantics(
      container: true,
      button: true,
      label: spokenWords(_spoken),
      onTapHint: _isLost ? 'look at this plan' : 'switch to this way',
      onTap: widget.onSwitch,
      child: BesideLine(
        columns,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapUp: _tapped,
          child: LineRow(
            columns: columns,
            minHeight: kLineTarget,
            middle: _middle,
            bodyTop: isStacked ? 6 : 11,
            marks: [
              (x: columns.signs, dy: 0, child: ExcludeSemantics(child: _sign)),
            ],
            trailing: isStacked ? null : link,
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 5,
              children: [
                ExcludeSemantics(child: _boarding(context)),
                if (!_isLost) _outcome(context),
                if (isStacked) link,
                const SizedBox(height: 2),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget get _sign => switch (_letter) {
    final letter? => PlanSign(
      letter,
      look: _isLost ? PlanSignLook.lost : PlanSignLook.open,
    ),
    null => const WayRing(),
  };

  /// "or ICE 91 09:55", "or from Paris Est TGV 9577 20:55".
  Widget _boarding(BuildContext context) {
    final quiet = _isLost ? AppText.bodyFaint : AppText.bodyMuted;
    return Wrap(
      spacing: 8,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        // One of several ways on, not the next of this one.
        if (!_isLost) Text('or', style: quiet),
        if (branch.boardedAt case final station?)
          Text('from $station', style: _isLost ? quiet : AppText.body),
        RideBadge(branch.ride, isLost: _isLost, isSmall: true),
        if (_isLost)
          Text(lostWayWords(branch.way, now: widget.now), style: quiet)
        else
          ClockText(_time),
      ],
    );
  }

  Widget _outcome(BuildContext context) {
    final way = branch.way;
    final back = way.backOn;
    if (back != null) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        // The icon has room of its own: the names stand under each other.
        spacing: 3,
        children: [
          Semantics(
            container: true,
            button: true,
            label: 'Gets back on ${rideLabel(back)}',
            onTapHint: 'see what this means',
            onTap: widget.onSign,
            child: BackIcon(key: _back),
          ),
          Flexible(
            child: ExcludeSemantics(child: RideBadge(back, isSmall: true)),
          ),
        ],
      );
    }
    final muted = AppText.bodyMuted;
    final place = _endsAt;
    return ExcludeSemantics(
      child: Text.rich(
        TextSpan(
          children: [
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Icon(
                  UiIcons.destination,
                  size: 14,
                  color: AppColors.muted,
                ),
              ),
            ),
            if (place != null) TextSpan(text: '$place '),
            timeSpan(way.arrival, tz: way.way.itinerary.endTz),
            if (laterWords(way) case final later?)
              TextSpan(text: ', $later', style: muted),
          ],
        ),
        style: AppText.body,
      ),
    );
  }

  /// Where it ends, when that is not where the journey shown does.
  String? get _endsAt {
    final way = branch.way;
    if (way.later != null) return null;
    return shortStationName(
      way.way.plan?.toName ?? way.way.itinerary.legs.last.toName,
    );
  }

  /// "Or take ICE 91, 09:55, there at 11:26, 30 min later, Plan C".
  String get _spoken {
    final way = branch.way;
    final from = branch.boardedAt;
    final where = from == null ? '' : ' from $from';
    final plan = switch (_letter) {
      final letter? => 'Plan $letter',
      null => 'not saved',
    };
    if (_isLost) {
      return '$plan no longer works, ${rideLabel(branch.ride)} '
          '${lostWayWords(way, now: widget.now)}';
    }
    final place = _endsAt;
    return [
      'Or take ${rideLabel(branch.ride)}$where',
      ClockText.spoken(_time),
      if (way.backOn case final back?)
        'back on ${rideLabel(back)}'
      else
        '${place == null ? 'there' : 'at $place'} at '
            '${formatTime(way.arrival, tz: way.way.itinerary.endTz)}',
      if (way.backOn == null) ?laterWords(way),
      plan,
    ].join(', ');
  }
}
