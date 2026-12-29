import 'package:flutter/widgets.dart';

import '../../../constants/mode_looks.dart';
import '../../../models/itinerary.dart';
import '../../../navigation/routes.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text.dart';
import '../../../theme/journey_metrics.dart';
import '../../../theme/text_formats.dart';
import '../../../theme/ui_icons.dart';
import '../../../utils/journey_colors.dart';
import '../../../utils/journey_line.dart';
import '../../../utils/journey_progress.dart';
import '../../../utils/leg_helper.dart';
import '../../../utils/reported_time.dart';
import '../../group_heading.dart';
import '../../sheet_option.dart';
import '../line/back_icon.dart';
import '../line/clock_text.dart';
import '../line/line_strokes.dart';
import '../line/line_time.dart';
import '../line/plan_sign.dart';
import '../line/platform_plate.dart';
import '../line/step_ring.dart';

const double _kRing = JourneyMetrics.ring;

/// Every sign of the itinerary with its name and what it says, drawn as the
/// page draws it.
class SignsSheet extends StatelessWidget with Sheet<Never> {
  const SignsSheet({super.key, required this.ride});

  /// Lends the signs its colour and icon, so that they look as on the page the
  /// rider came from; null for a journey without one.
  final Leg? ride;

  @override
  String get routeLabel => 'All signs';

  @override
  Widget build(BuildContext context) => ActionSheetCard(
    title: 'All signs',
    options: [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            const GroupHeading('The line'),
            ..._line(context),
            const GroupHeading('Now and next'),
            ..._now(context),
            const GroupHeading('Tracks'),
            ..._tracks(),
            const GroupHeading('Times'),
            ..._times(),
            const GroupHeading('Other ways'),
            ..._otherWays(),
          ],
        ),
      ),
    ],
  );

  IconData get _icon => switch (ride) {
    final ride? => legIcon(ride),
    null => lookOf(TransitMode.regionalRail).icon,
  };

  Color _ink(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final ride = this.ride;
    return ride == null ? accent : rideInk(ride, accent);
  }

  static StepRing _onStreet(IconData icon) =>
      StepRing(icon: icon, color: kStreetLegColor);

  List<Widget> _line(BuildContext context) {
    final ink = _ink(context);
    StepRing ring(StepLook look) =>
        StepRing(icon: _icon, color: ink, look: look);
    return [
      _Sign(
        _Piece(
          ring: ring(StepLook.ahead),
          paint: (canvas, x, height) =>
              paintSolid(canvas, x, _kRing, height, ink, kLineWidth),
        ),
        'Riding',
        'Solid, in the colour of its line.',
      ),
      _Sign(
        _Piece(
          ring: _onStreet(lookOf(TransitMode.bike).icon),
          paint: (canvas, x, height) => paintSolid(
            canvas,
            x,
            _kRing,
            height,
            kStreetLegColor,
            kLineWidth,
          ),
        ),
        'By bike or car',
        'Your own or a shared one. It leaves when you do.',
      ),
      _Sign(
        _Piece(
          paint: (canvas, x, height) =>
              paintOnFoot(canvas, x, 0, height, 4, kStreetLegColor),
        ),
        'On foot',
        'Blocks, not a solid line.',
      ),
      _Sign(
        _Piece(
          paint: (canvas, x, height) => paintBudget(
            canvas,
            x,
            0,
            height,
            kStreetLegColor,
            const LineStretch(there: 7, onFoot: 5, seconds: 7 * 60),
          ),
        ),
        'Time to change',
        'The blocks are the walk. What stays empty is to spare.',
      ),
      _Sign(
        _Piece(
          ring: ring(StepLook.atRisk),
          isRingLast: true,
          paint: (canvas, x, height) => paintBudget(
            canvas,
            x,
            0,
            height - _kRing,
            AppColors.alertIcon,
            const LineStretch(there: 2, onFoot: 1, seconds: 2 * 60),
          ),
        ),
        'Tight',
        'Shorter than planned, and only just enough.',
      ),
      _Sign(
        _Piece(
          ring: ring(StepLook.broken),
          isRingLast: true,
          paint: (canvas, x, height) => paintOnFoot(
            canvas,
            x,
            height - _kRing - 16,
            height - _kRing - 4,
            1,
            AppColors.destructive,
          ),
        ),
        'It doesn’t work',
        'You get there too late for it, or it is cancelled.',
      ),
      _Sign(
        _Piece(
          height: 96,
          ring: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _onStreet(lookOf(TransitMode.walk).icon),
              _onStreet(UiIcons.origin),
            ],
          ),
          paint: (canvas, x, height) => paintBudget(
            canvas,
            x,
            _kRing,
            height - _kRing,
            kStreetLegColor,
            const LineStretch(there: 4, onFoot: 2, seconds: 4 * 60),
          ),
        ),
        'Another station',
        'Off here, on there, and on foot between the two.',
      ),
    ];
  }

  List<Widget> _now(BuildContext context) {
    final ink = _ink(context);
    final accent = AppColors.accentOf(context);
    return [
      _Sign(
        _Piece(
          height: _kRing,
          ring: StepRing(icon: _icon, color: ink, look: StepLook.next),
        ),
        'Next',
        'The ride to take next, and its platform.',
      ),
      _Sign(
        _Piece(
          height: 44,
          paint: (canvas, x, height) {
            final now = height / 2;
            final behind = ink.withValues(alpha: kTravelledOpacity);
            paintSolid(canvas, x, 0, now, behind, kLineWidth);
            paintSolid(canvas, x, now, height, ink, kLineWidth);
            paintNow(canvas, Offset(x, now), accent);
          },
        ),
        'Now',
        'The time it is. What is behind it is faint.',
      ),
    ];
  }

  static const String _track = '4';

  List<Widget> _tracks() => const [
    _Sign(
      _Fitted(PlatformPlate(_track)),
      'It leaves from here',
      'The box is filled for the next ride.',
    ),
    _Sign(
      _Fitted(PlatformPlate.quiet(_track)),
      'It gets in here',
      'Plain, as you don’t have to look for it.',
    ),
    _Sign(
      _Fitted(PlatformPlate(null)),
      'Not known yet',
      'A dash until somebody says which.',
    ),
  ];

  static const Duration _late = Duration(minutes: 9);

  static ReportedTime _time({required bool isLive, Duration? delay}) =>
      ReportedTime(
        shown: DateTime(2030, 6, 1, 9, 24).add(delay ?? Duration.zero),
        tz: null,
        delay: delay,
        isLive: isLive,
      );

  List<Widget> _times() => [
    _Sign(ClockText(_time(isLive: true)), 'Live', 'Reported, and on time.'),
    _Sign(
      LineTime(_time(isLive: true, delay: _late), width: _Sign.width),
      'Late',
      'Reported, and by how much.',
    ),
    _Sign(
      ClockText(_time(isLive: false)),
      'Timetable',
      'Nobody reports it live.',
    ),
    _Sign(
      ClockText(_time(isLive: false), isLost: true),
      'Out of reach',
      'Nobody gets there on this way.',
    ),
    _Sign(
      Text('≈5m', style: AppText.body),
      'About',
      'An estimate: a platform isn’t known yet.',
    ),
  ];

  List<Widget> _otherWays() => [
    const _Sign(
      PlanSign('B'),
      'Another plan',
      'What to take for it, and when.',
    ),
    const _Sign(
      WayRing(),
      'No plan yet',
      'Put together from two plans. The bookmark saves it.',
    ),
    const _Sign(
      BackIcon(),
      'Back on your train',
      'It gets on to the same later train.',
    ),
    _Sign(
      Icon(UiIcons.destination, size: 16, color: AppColors.muted),
      'There',
      'When you arrive with it.',
    ),
    const _Sign(
      PlanSign('B', look: PlanSignLook.needed),
      'It carries on',
      'The plan that still gets there soonest.',
    ),
    _Sign(
      _Piece(
        paint: (canvas, x, height) {
          final ink = kStreetLegColor.withValues(alpha: kTravelledOpacity);
          paintSolid(canvas, x, 0, height, ink, kQuietLineWidth);
          paintQuietStop(canvas, Offset(x, height / 2), ink);
        },
      ),
      'Folded',
      'It no longer works. Tap it to see it in full.',
    ),
    const _Sign(
      PlanSign.add(),
      'Backup from here',
      'Adds a plan for when this change fails.',
    ),
  ];
}

/// One sign, what it is called, and what it says.
class _Sign extends StatelessWidget {
  const _Sign(this.sign, this.name, this.says);

  final Widget sign;
  final String name;
  final String says;

  /// Room for a time.
  static const double width = 60;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Row(
      children: [
        SizedBox(
          width:
              width *
              JourneyMetrics.timeColumnOf(context) /
              JourneyMetrics.timeColumn,
          child: ExcludeSemantics(child: Center(child: sign)),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: TextFormats.bodyMedium.copyWith(color: AppColors.black),
              ),
              Text(says, style: AppText.footnote),
            ],
          ),
        ),
      ],
    ),
  );
}

/// A sign as wide as the column at most.
class _Fitted extends StatelessWidget {
  const _Fitted(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      FittedBox(fit: BoxFit.scaleDown, child: child);
}

typedef _Paint = void Function(Canvas canvas, double x, double height);

/// A piece of the line, drawn by the strokes the page is.
class _Piece extends StatelessWidget {
  const _Piece({
    this.paint,
    this.ring,
    this.isRingLast = false,
    this.height = 58,
  });

  final _Paint? paint;
  final Widget? ring;
  final bool isRingLast;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: _kRing,
    height: height,
    child: CustomPaint(
      painter: _PiecePainter(paint),
      child: ring == null
          ? null
          : Align(
              alignment: isRingLast
                  ? Alignment.bottomCenter
                  : Alignment.topCenter,
              child: ring,
            ),
    ),
  );
}

class _PiecePainter extends CustomPainter {
  const _PiecePainter(this.draw);
  final _Paint? draw;

  @override
  void paint(Canvas canvas, Size size) =>
      draw?.call(canvas, size.width / 2, size.height);

  @override
  bool shouldRepaint(_PiecePainter old) => true;
}
