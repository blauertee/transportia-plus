import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/app_text.dart';
import '../../../theme/journey_metrics.dart';
import '../../../theme/text_formats.dart';
import '../../../theme/ui_icons.dart';
import '../../../utils/journey_colors.dart';
import '../../../utils/journey_line.dart';
import '../../../utils/leg_helper.dart';
import '../../../utils/leg_notices.dart' show LegNotice;
import '../../../utils/line_notices.dart';
import '../../../utils/line_words.dart';
import '../../../utils/reported_time.dart';
import '../../../utils/station_names.dart';
import 'clock_text.dart';
import 'line_columns.dart';
import 'line_notice.dart';
import 'line_row.dart';
import 'line_taps.dart';
import 'line_time.dart';
import 'platform_plate.dart';
import 'ride_heading.dart';
import 'step_ring.dart';

/// A place on the line: when the rider is there, its name, and under it what
/// the way on from it takes.
class PlaceRow extends StatelessWidget {
  const PlaceRow({
    super.key,
    required this.line,
    required this.step,
    required this.columns,
    required this.isStacked,
    required this.onTap,
    this.extraMark,
  });

  final JourneyLine line;
  final int step;
  final LineColumns columns;
  final bool isStacked;
  final ValueChanged<LineTap> onTap;

  /// The cross right under its ring.
  final LineRowMark? extraMark;

  static const LineTap _showAnyway = LineTap(LineTapKind.showAnyway);

  LineStep get _here => line.steps[step];

  /// Folded away with the rest of a journey that breaks.
  bool get _isFolded => line.isLost(step);
  bool get _isLost => _isFolded || line.isOutOfReach(step);

  /// On the plan that carries on.
  bool get _isOnWayOn => line.partOf(step) == LinePart.wayOn;

  /// When the journey that broke would have been here.
  ReportedTime? get _insteadOf => _here.insteadOf?.time;

  /// The next ride leaves from another place, and this one is only walked from.
  bool get _leadsElsewhere => line.leadsElsewhere(step);

  bool get _leadsToWheels =>
      line.steps.elementAtOrNull(step + 1)?.ride?.isOnWheels ?? false;

  @override
  Widget build(BuildContext context) {
    final here = _here;
    final time = here.time;
    final departures = here.stop == null || _isFolded
        ? null
        : LineTap(LineTapKind.departures, step: step);
    final track = _track;
    final name = PlaceName(
      here.name,
      besides: _besides,
      style: TextFormats.calloutMedium
          .onLine(kLineNameHeight)
          .copyWith(color: _isLost ? AppColors.faint : AppColors.black),
    );
    final nameTap = _isFolded ? _showAnyway : departures;
    return LineRow(
      columns: columns,
      spoken: _spoken(),
      spokenTap: departures,
      spokenHint: 'see departures here',
      onSpokenTap: onTap,
      minHeight:
          (LineTime.hasNote(time, isLost: _isLost, insteadOf: _insteadOf)
              ? JourneyMetrics.ring + _noteRoom * (isStacked ? 2 : 1)
              : JourneyMetrics.ring) +
          ClockZone.heightOf(context, time),
      middle: JourneyMetrics.ring / 2,
      bodyTop: math.max(
        0,
        (JourneyMetrics.ring -
                MediaQuery.textScalerOf(context).scale(kLineNameHeight)) /
            2,
      ),
      time: time == null
          ? null
          : LineTime(
              time,
              width: columns.timesEnd,
              isLost: _isLost,
              insteadOf: _insteadOf,
            ),
      marks: [
        // A folded one has a small ring on its line.
        if (!_isFolded)
          (
            x: _isOnWayOn ? columns.wayOn : columns.line,
            dy: 0,
            child: StepRing(
              icon: _icon,
              color: kStreetLegColor,
              look: _isGone ? StepLook.gone : StepLook.ahead,
            ),
          ),
        ?extraMark,
      ],
      trailing: isStacked ? null : track,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (nameTap == null) name else LineTapSpot(nameTap, child: name),
          if (isStacked) ?track,
        ],
      ),
      footer: _footer(context),
    );
  }

  Widget? get _track =>
      !_isFolded && _here.track != null || line.awaitsTrack(step)
      ? PlatformPlate.quiet(_here.track)
      : null;

  /// A delay under the time.
  static const double _noteRoom = 14;

  bool get _isGone => line.isOutOfReach(step) || line.hasPassed(step);

  IconData get _icon {
    final here = _here;
    final walk = here.walk;
    if (here.kind == LineStepKind.finish) return UiIcons.destination;
    if (here.staysSeated) return UiIcons.staysSeated;
    // Off here and on right there. To another station it is a walk, and a bike
    // or a car waits outside.
    final changes =
        here.kind == LineStepKind.change &&
        !_leadsElsewhere &&
        !_leadsToWheels &&
        !here.isOffWheels;
    if (changes) return UiIcons.changes;
    return walk == null ? UiIcons.origin : legIcon(walk);
  }

  /// The places a walk leads to and comes from, by their short names.
  Set<String> get _besides => {
    for (final at in [step - 1, step + 1])
      if (at >= 0)
        if (line.steps.elementAtOrNull(at) case final beside?
            when beside.isPlace)
          shortStationName(beside.name),
  };

  /// "09:24, live, on time, Change at Berlin Hbf, Track 16".
  String _spoken() {
    final here = _here;
    final time = here.time;
    final what = switch (here.kind) {
      LineStepKind.setOff || LineStepKind.goOn => 'Start at',
      LineStepKind.board => 'Get on at',
      LineStepKind.finish => 'Arrive at',
      LineStepKind.change when here.staysSeated => 'Stay seated at',
      _ when here.isOffWheels => 'At',
      LineStepKind.change when !_leadsElsewhere => 'Change at',
      _ => 'Get off at',
    };
    return [
      if (time != null) ClockText.spoken(time, isLost: _isLost),
      if (_isOnWayOn) ?wayOnWords(line),
      here.isNamed ? '$what ${here.name}' : here.name,
      if (here.track case final track?)
        'Track $track'
      else if (_track != null)
        PlatformPlate.unknownWords,
    ].join(', ');
  }

  Widget? _footer(BuildContext context) {
    final words = _isFolded ? null : stretchWordsOf(line, step);
    final notices = _isFolded ? const <LegNotice>[] : placeNotices(line, step);
    if (words == null && notices.isEmpty) return null;
    final tap = stretchTapOf(line, step);
    // Staying seated there is nothing to do, and so nothing to open.
    final opens = _here.walk != null || line.offersBackup(step);
    final said = words == null ? null : _words(context, words, opens: opens);
    final notice = notices.isEmpty ? null : LineNotice(notices);
    // The map can't tell what an operator says, so that opens on its own.
    final isApart = tap.kind == LineTapKind.walkOnMap && notice != null;
    final spoken = [
      ?words?.whole,
      if (line.isBreak(step))
        'for ${rideLabel(line.steps[line.lostRide!].ride!)}',
    ];
    final title = notices.firstOrNull?.title;
    Widget column(List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 3, bottom: 5),
      child: !opens
          ? column([?said, ?notice])
          : isApart
          ? column([
              _tappable(tap, spoken, said!),
              _tappable(LineTap(LineTapKind.change, step: step), [
                title!,
              ], notice),
            ])
          : _tappable(tap, [...spoken, ?title], column([?said, ?notice])),
    );
  }

  Widget _tappable(LineTap tap, List<String> spoken, Widget child) => Semantics(
    button: true,
    label: spokenWords(spoken.join(', ')),
    onTapHint: stretchHintOf(tap),
    onTap: () => onTap(tap),
    excludeSemantics: true,
    child: LineTapSpot(tap, child: child),
  );

  Widget _words(
    BuildContext context,
    StretchWords words, {
    required bool opens,
  }) {
    final muted = AppText.bodyMuted;
    final isBroken = line.isBreak(step);
    final loud = isBroken && !line.isBreakBehind
        ? readableInk(kMissedChangeColor)
        : words.isTight && !isBroken
        ? readableInk(AppColors.alertIcon)
        : null;
    final timeStyle = line.isOutOfReach(step) || line.isBreakBehind && isBroken
        ? muted
        : loud == null
        ? AppText.body
        : TextFormats.bodyBold.copyWith(color: loud);
    final pieces = [
      if (words.note case final note?) (note, muted),
      if (words.time case final time?)
        (time, _here.staysSeated ? muted : timeStyle),
      if (words.walk case final walk?) (walk, muted),
    ];
    final joined = [
      for (final (i, piece) in pieces.indexed) ...[
        if (i > 0) (', ', muted),
        piece,
      ],
    ];
    if (opens) return TextWithIcon(joined, icon: UiIcons.next);
    return Text.rich(
      TextSpan(
        children: [
          for (final (text, style) in joined)
            TextSpan(text: text, style: style),
        ],
      ),
    );
  }
}
