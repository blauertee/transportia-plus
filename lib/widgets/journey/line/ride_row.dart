import 'package:flutter/widgets.dart';

import '../../../models/itinerary.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text.dart';
import '../../../theme/journey_metrics.dart';
import '../../../theme/text_formats.dart';
import '../../../theme/ui_icons.dart';
import '../../../utils/color_utils.dart';
import '../../../utils/duration_formatter.dart';
import '../../../utils/journey_colors.dart';
import '../../../utils/journey_line.dart';
import '../../../utils/leg_helper.dart';
import '../../../utils/line_notices.dart';
import '../../../utils/line_words.dart';
import '../../../utils/street_ride.dart';
import '../../../utils/walk_target.dart';
import '../leg_notice_stack.dart';
import 'clock_text.dart';
import 'line_columns.dart';
import 'line_notice.dart';
import 'line_row.dart';
import 'line_strokes.dart';
import 'line_taps.dart';
import 'line_time.dart';
import 'platform_plate.dart';
import 'ride_heading.dart';
import 'step_ring.dart';

/// Said of a shared vehicle that is gone since the search.
const String _kGoneWords = 'No longer there';

/// A ride on the line: when it leaves, what it is called, where it goes and
/// from which platform; under it how long it takes, and what is wrong with it.
class RideRow extends StatelessWidget {
  const RideRow({
    super.key,
    required this.line,
    required this.step,
    required this.columns,
    required this.isStacked,
    required this.isOpen,
    required this.onTap,
  });

  final JourneyLine line;
  final int step;
  final LineColumns columns;
  final bool isStacked;

  /// Whether its stops show.
  final bool isOpen;
  final ValueChanged<LineTap> onTap;

  LineStep get _here => line.steps[step];
  Leg get _ride => _here.ride!;

  /// The one ride nobody gets on.
  bool get _isLostRide => step == line.lostRide;

  /// Folded away with the rest of a journey that breaks; the ride it breaks at
  /// stands for it.
  bool get _isFolded => line.isLost(step);
  bool get _isUnreached => _isFolded || line.isOutOfReach(step);

  /// A shared vehicle that is no longer there. Nothing else is lost for it: the
  /// trains still run.
  bool get _isVehicleGone => _ride.isOnWheels && _ride.cancelled;

  bool get _isBrokenOff =>
      _isVehicleGone ||
      // One missed that the rider takes all the same runs as any other.
      _isLostRide && !(line.showsAnyway && line.missed != null);

  bool get _isNext => step == line.nextRide;

  LineTap get _tap => _isFolded
      ? const LineTap(LineTapKind.showAnyway)
      : LineTap(
          _ride.isOnWheels ? LineTapKind.change : LineTapKind.stops,
          step: step,
        );

  StepLook get _look {
    if (_isBrokenOff) return StepLook.broken;
    if (line.isOutOfReach(step) || line.hasPassed(step)) {
      return StepLook.gone;
    }
    if (_isChangeTight) return StepLook.atRisk;
    return _isNext ? StepLook.next : StepLook.ahead;
  }

  bool get _isChangeTight {
    final from = line.steps[step - 1].kind == LineStepKind.board
        ? step - 2
        : step - 1;
    return line.stretchOf(from)?.isTight ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final time = _here.time!;
    final isTimeLost = _isUnreached || _ride.cancelled;
    final plate = _plate();
    // Those after the ride it breaks at are only named.
    final isNamedOnly = _isFolded && !_isLostRide;
    final headingHeight = isNamedOnly ? kLineNameHeight : kLineBadgeHeight;
    return LineRow(
      columns: columns,
      spoken: _spoken(),
      tap: _tap,
      spokenTap: isNamedOnly ? null : _tap,
      spokenHint: _isFolded
          ? 'see the rest all the same'
          : _ride.isOnWheels
          ? 'see what you can do here'
          : isOpen
          ? 'hide its stops'
          : 'see its stops',
      onSpokenTap: onTap,
      minHeight:
          (LineTime.hasNote(time, isLost: isTimeLost)
              ? JourneyMetrics.ring + _noteRoom
              : JourneyMetrics.ring) +
          ClockZone.heightOf(context, time),
      middle: JourneyMetrics.ring / 2,
      bodyTop: (JourneyMetrics.ring - headingHeight) / 2,
      time: LineTime(
        time,
        width: columns.timesEnd,
        isLost: isTimeLost,
        format: _isNext ? TextFormats.calloutBold : TextFormats.body,
      ),
      marks: [
        if (!isNamedOnly)
          (
            x: line.partOf(step) == LinePart.wayOn
                ? columns.wayOn
                : columns.line,
            dy: 0,
            child: StepRing(
              icon: legIcon(_ride),
              color: rideInk(_ride, AppColors.accentOf(context)),
              onColor: onLineColorOrAccent(
                _ride.routeColor,
                _ride.routeTextColor,
              ),
              look: _look,
            ),
          ),
      ],
      trailing: isStacked ? null : plate,
      trailingHeight: kLineBadgeHeight,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _heading(isSmall: isNamedOnly),
          if (isStacked && plate != null)
            Padding(padding: const EdgeInsets.only(top: 4), child: plate),
        ],
      ),
      footer: isNamedOnly ? null : _footer(context),
    );
  }

  static const double _noteRoom = 14;

  Widget _heading({required bool isSmall}) => !_ride.isOnWheels
      ? RideHeading(_ride, isLost: _isUnreached, isSmall: isSmall)
      : ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: isSmall ? kLineNameHeight : kLineBadgeHeight,
          ),
          child: Align(
            alignment: Alignment.centerLeft,
            heightFactor: 1,
            child: Text(
              wheelsName(_ride),
              style: TextFormats.calloutMedium.copyWith(
                color: _isVehicleGone || _isUnreached
                    ? AppColors.faint
                    : AppColors.black,
              ),
            ),
          ),
        );

  /// Which platform it was no longer matters once it has left.
  Widget? _plate() {
    if (_ride.isOnWheels || _ride.cancelled) return null;
    final isBehind = _isUnreached || line.hasPassed(step);
    final isKnown = _here.track != null || _here.part != null;
    if (isBehind) {
      return isKnown
          ? PlatformPlate.quiet(_here.track, part: _here.part)
          : null;
    }
    final expectsOne = _ride.transitMode?.runsToNumberedPlatforms ?? false;
    return isKnown || expectsOne
        ? PlatformPlate(_here.track, part: _here.part, isNext: _isNext)
        : null;
  }

  /// "Next, 09:27, live, on time, take ICE 597 to München Hbf, Track 4". Why it
  /// can't be taken stands under it.
  String _spoken() {
    final isLost = _isUnreached || _ride.cancelled;
    final time = ClockText.spoken(_here.time!, isLost: isLost);
    final headsign = _ride.headsign?.trim() ?? '';
    final what = _ride.isOnWheels
        ? wheelsName(_ride)
        : '${isLost ? '' : 'take '}${rideLabel(_ride)}';
    return [
      if (_isNext) 'Next',
      if (line.partOf(step) == LinePart.wayOn) ?wayOnWords(line),
      time,
      what,
      if (headsign.isNotEmpty) 'to ${stopInWords(headsign)}',
      ?_here.part,
      if (_here.track case final track?)
        'Track $track'
      else if (!_isUnreached && _plate() != null && _here.part == null)
        'Track not known yet',
      if (_look == StepLook.atRisk) 'the change to it is tight',
    ].join(', ');
  }

  // ------------------------------------------------------------- under it

  Widget _footer(BuildContext context) {
    final notices = rideNotices(_ride);
    return Padding(
      padding: EdgeInsets.only(top: 3, bottom: _isFolded ? 12 : 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 3,
        children: [
          if (_isVehicleGone)
            Text(_kGoneWords, style: _brokenStyle)
          else if (_isBrokenOff)
            _broken(),
          if (!_isFolded) _about(context),
          if (!_isFolded && line.takesBike(step))
            _BikesOnBoard(_ride.bikesAllowed),
          if (notices.isNotEmpty)
            isOpen ? LegNoticeStack(notices) : LineNotice(notices),
        ],
      ),
    );
  }

  static TextStyle get _brokenStyle =>
      TextFormats.bodyBold.copyWith(color: readableInk(kMissedChangeColor));

  /// Why nobody gets on it, and what shows the rest all the same.
  Widget _broken() => SizedBox(
    width: double.infinity,
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 12,
      runSpacing: 6,
      children: [
        Text(
          breakWords(line)!,
          semanticsLabel: spokenWords(breakWords(line)!),
          style: _brokenStyle,
        ),
        if (_isFolded)
          ExcludeSemantics(
            child: LineLink(
              // One that doesn't run can only be read.
              line.missed == null ? 'See its stops' : 'Show anyway',
              icon: UiIcons.expand,
            ),
          ),
      ],
    ),
  );

  /// How long it takes, and what a tap opens.
  Widget _about(BuildContext context) {
    final muted = AppText.bodyMuted;
    if (_ride.isOnWheels) {
      return TextWithIcon([(wheelsInWords(_ride), muted)], icon: UiIcons.next);
    }
    final takes = formatDuration(_here.ends.difference(_here.starts).inSeconds);
    final count = _ride.intermediateStops.length;
    return TextWithIcon([
      ('$takes · ', muted),
      (
        switch (count) {
          0 => 'Details',
          1 => '1 stop',
          _ => '$count stops',
        },
        TextFormats.footnote.copyWith(color: AppColors.accentOf(context)),
      ),
    ], icon: isOpen ? UiIcons.collapse : UiIcons.expand);
  }
}

/// Whether bikes may come on a ride between two on the rider's own; null where
/// the timetable doesn't say.
class _BikesOnBoard extends StatelessWidget {
  const _BikesOnBoard(this.isAllowed);

  final bool? isAllowed;

  @override
  Widget build(BuildContext context) {
    final isRefused = isAllowed == false;
    final ink = isRefused ? readableInk(kMissedChangeColor) : AppColors.muted;
    return Row(
      children: [
        Icon(UiIcons.bikeOnBoard, size: 16, color: ink),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            switch (isAllowed) {
              true => 'Bikes allowed',
              false => 'No bikes allowed',
              null => 'Not known whether bikes are allowed',
            },
            style: (isRefused ? TextFormats.bodyBold : TextFormats.body)
                .copyWith(color: ink),
          ),
        ),
      ],
    );
  }
}
