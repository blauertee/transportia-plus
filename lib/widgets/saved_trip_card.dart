import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/itinerary.dart';
import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../services/itinerary_refresh_service.dart';
import '../theme/app_colors.dart';
import '../utils/still_works.dart';
import '../utils/journey_colors.dart';
import '../utils/itinerary_leg_utils.dart';
import '../utils/changeover.dart';
import '../utils/color_utils.dart';
import '../utils/duration_formatter.dart';
import '../utils/journey_graph.dart';
import '../utils/leg_helper.dart';
import '../utils/ride_columns.dart';
import '../utils/time_utils.dart';
import '../utils/trip_plan_summary.dart';
import 'custom_card.dart';
import 'icon_badge.dart';
import 'plan_letter_tag.dart';
import 'route_badge_pill.dart';

/// How long either side of departure a trip reads "Departing now".
const int _kDepartingSeconds = 60;

/// One entry in a list of saved trips.
///
/// Shows where the trip goes, when it leaves and how long that is from now,
/// plus how much the app currently knows about it — a saved trip is always
/// a snapshot, so saying nothing about its freshness would be a claim in
/// itself.
class SavedTripCard extends StatefulWidget {
  const SavedTripCard({
    super.key,
    required this.trip,
    this.onTap,
    this.onLongPress,
    this.freshness,
    this.margin,
    this.now,
  }) : group = null,
       onOpenPlan = null,
       recovery = null;

  /// A trip with plans: a row for each, Plan A first, their rides and
  /// times lined up in columns, and under each other plan what it is for
  /// and what it costs.
  SavedTripCard.plans({
    super.key,
    required TripGroup this.group,
    this.onTap,
    this.onLongPress,
    this.onOpenPlan,
    this.margin,
    this.recovery,
    this.now,
  }) : trip = group.main,
       freshness = null;

  final SavedTrip trip;

  /// The trip's plans, for [SavedTripCard.plans]; [trip] is its Plan A.
  final TripGroup? group;

  /// Opens one of the other plans, from its row.
  final ValueChanged<SavedTrip>? onOpenPlan;

  /// The way out when Plan A breaks, shown under the plans that still work.
  final ({String label, VoidCallback onTap})? recovery;

  /// The clock, for tests; the real one when null.
  final DateTime? now;

  /// Rows shown for the plans besides A; the rest are counted.
  static const int maxPlanRows = 2;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// What the last refresh established, when one has run. Null means the
  /// trip has not been checked yet, which is the normal state in a list.
  final ItineraryFreshness? freshness;

  final EdgeInsetsGeometry? margin;

  @override
  State<SavedTripCard> createState() => _SavedTripCardState();
}

class _SavedTripCardState extends State<SavedTripCard> {
  Timer? _countdownTicker;

  @override
  void initState() {
    super.initState();
    _countdownTicker = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _countdownTicker?.cancel();
    super.dispose();
  }

  /// The dot's colour for a trip with plans on the day, from Plan A's stored
  /// live times; null when nothing is wrong.
  static Color? _dayTint(TripGroup group) {
    final main = group.main.itinerary;
    if (PlanBreak.of(main) != null) return kMissedChangeColor;
    final atRisk = changeoversOf(
      buildDisplayLegs(main.legs),
    ).any((c) => c.isAtRisk);
    return atRisk ? AppColors.alertIcon : null;
  }

  DateTime get _now => widget.now ?? DateTime.now();

  bool get _isCancelled =>
      widget.freshness == ItineraryFreshness.changed ||
      widget.trip.itinerary.legs.any((leg) => leg.cancelled);

  @override
  Widget build(BuildContext context) {
    final trip = widget.trip;
    final accent = AppColors.accentOf(context);
    final group = widget.group;
    // A trip with plans is over once its last plan is: the rider may have
    // taken any of them.
    final isPast = group?.isPastAt(_now) ?? trip.arrivalTime.isBefore(_now);

    // Not faded: the Past heading and "Completed" already say it, and a
    // faded card read as disabled.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: CustomCard.elevated(
        margin:
            widget.margin ??
            const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        padding: const EdgeInsets.all(14),
        borderRadius: BorderRadius.circular(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconBadge(
                  icon: group == null
                      ? LucideIcons.bookmark
                      : LucideIcons.layers,
                  size: 36,
                  iconSize: 18,
                  backgroundColor: AppColors.accentWash(accent),
                  iconColor: accent,
                  borderRadius: BorderRadius.circular(10),
                ),
                const SizedBox(width: 12),
                Expanded(child: _routeSummary(trip)),
                _StatusDot(
                  freshness: widget.freshness,
                  isPast: isPast,
                  isCancelled: _isCancelled,
                  dayTint: group == null ? null : _dayTint(group),
                ),
                // On every card: a long press alone is found by nobody.
                if (widget.onLongPress case final onMore?)
                  _MoreButton(onTap: onMore),
              ],
            ),
            const SizedBox(height: 12),
            if (group != null && group.hasPlans) ...[
              _plansMetaRow(context, group, isPast: isPast),
              const SizedBox(height: 6),
              _Plans(
                group: group,
                isPast: isPast,
                onOpenPlan: widget.onOpenPlan,
                onPastPlans: widget.onLongPress,
                recovery: widget.recovery,
                now: _now,
              ),
            ] else ...[
              _metaRow(context, trip, isPast: isPast),
              if (trip.itinerary.legs.isNotEmpty) ...[
                const SizedBox(height: 10),
                _LegBadges(legs: trip.itinerary.legs),
              ],
            ],
          ],
        ),
      ),
    );
  }

  /// Where the trip goes is what tells two saved trips apart at a glance, so
  /// the destination (or the rider's own name for the trip) is the title and
  /// where it starts is the line under it.
  Widget _routeSummary(SavedTrip trip) {
    final label = trip.label?.trim();
    final hasCustomLabel = label != null && label.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          hasCustomLabel ? label : trip.toName,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: AppColors.black,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 2),
        Text(
          hasCustomLabel
              ? '${trip.fromName} → ${trip.toName}'
              : 'from ${trip.fromName}',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: AppColors.black.withValues(alpha: 0.6),
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  Widget _metaRow(
    BuildContext context,
    SavedTrip trip, {
    required bool isPast,
  }) {
    final departure = trip.departureTime.toLocal();
    final leaves = '${formatRelativeDay(departure)} ${formatTime(departure)}';
    final arrives = formatTime(trip.arrivalTime);
    final style = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      color: AppColors.black.withValues(alpha: 0.7),
    );

    return Row(
      children: [
        Icon(
          LucideIcons.clock,
          size: 14,
          color: AppColors.black.withValues(alpha: 0.5),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '$leaves – $arrives',
            style: style,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        _relativeLabel(context, trip, isPast: isPast),
      ],
    );
  }

  /// A trip with plans: the day, and how many plans (a past trip counts
  /// its other plans under its row). Each plan's own times are on its row
  /// below, in columns.
  Widget _plansMetaRow(
    BuildContext context,
    TripGroup group, {
    required bool isPast,
  }) {
    final day = formatRelativeDay(group.main.departureTime, now: _now);
    return Row(
      children: [
        Icon(
          LucideIcons.calendar,
          size: 14,
          color: AppColors.black.withValues(alpha: 0.5),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            isPast ? day : '$day · ${group.plans.length} plans',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.black.withValues(alpha: 0.7),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        _relativeLabel(context, group.main, isPast: isPast),
      ],
    );
  }

  Widget _relativeLabel(
    BuildContext context,
    SavedTrip trip, {
    required bool isPast,
  }) {
    if (_isCancelled) {
      return Text(
        'Cancelled',
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: AppColors.disrupted,
        ),
      );
    }

    if (isPast) {
      return Text(
        'Completed',
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppColors.black.withValues(alpha: 0.5),
        ),
      );
    }

    // Departing only around the minute it leaves: after that the rider is
    // on the way, and the card says so until the trip is over.
    final secondsUntil = trip.departureTime.difference(_now).inSeconds;
    final text = secondsUntil < -_kDepartingSeconds
        ? 'On the way'
        : secondsUntil < _kDepartingSeconds
        ? 'Departing now'
        : 'in ${formatDuration(secondsUntil)}';

    // Beside a broken Plan A, the accent would read as all is well.
    final broken = switch (widget.group) {
      final group? => PlanBreak.of(group.main.itinerary) != null,
      null => false,
    };
    return Text(
      text,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: broken
            ? AppColors.black.withValues(alpha: 0.6)
            : AppColors.accentOf(context),
      ),
    );
  }
}

/// A past trip's other plans, as one line: what each was for no longer
/// matters once the trip is over. Opens the trip's sheet.
class _PastPlans extends StatelessWidget {
  const _PastPlans({required this.count, required this.onTap});

  final int count;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = count == 1 ? '1 other plan' : '$count other plans';
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(
          children: [
            Text(
              text,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.black.withValues(alpha: 0.6),
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 2),
              Icon(
                LucideIcons.chevronRight,
                size: 14,
                color: AppColors.black.withValues(alpha: 0.6),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The card's ⋯: the same sheet as a long press, so managing a trip's plans
/// doesn't depend on knowing about long presses.
class _MoreButton extends StatelessWidget {
  const _MoreButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Semantics(
        button: true,
        label: 'Manage this trip',
        excludeSemantics: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 0, 8),
          child: Icon(
            LucideIcons.ellipsis,
            size: 20,
            color: AppColors.black.withValues(alpha: 0.5),
          ),
        ),
      ),
    );
  }
}

/// The trip's plans as one table, Plan A first: a row each, with when it
/// leaves, its rides and when it gets in. A ride several plans take sits in
/// one column, rides leaving the same station stand one above the other,
/// and the times have columns of their own, so where plans part and what
/// that costs read straight down the card. What a plan shares with Plan A
/// is drawn faint, so what differs stands out.
///
/// What live data says about Plan A goes under its row, and the rows after
/// it are then the plans that still work.
class _Plans extends StatelessWidget {
  const _Plans({
    required this.group,
    required this.isPast,
    required this.onOpenPlan,
    required this.onPastPlans,
    required this.recovery,
    required this.now,
  });

  final TripGroup group;
  final bool isPast;
  final DateTime now;
  final ValueChanged<SavedTrip>? onOpenPlan;

  /// Opens the trip's sheet, from a past trip's "2 other plans".
  final VoidCallback? onPastPlans;
  final ({String label, VoidCallback onTap})? recovery;

  SavedTrip get main => group.main;

  @override
  Widget build(BuildContext context) {
    final others = group.plans.skip(1).toList();
    if (isPast) {
      return _table(context, [
        _mainLine(),
      ], footer: _PastPlans(count: others.length, onTap: onPastPlans));
    }
    // From the stored live times: what the last check found.
    if (PlanBreak.of(main.itinerary) case final broken?) {
      return _broken(context, broken, others);
    }
    final risky = changeoversOf(
      buildDisplayLegs(main.itinerary.legs),
    ).where((c) => c.isAtRisk).firstOrNull;
    final warning = risky == null
        ? null
        : _Warning(text: atRiskMessage(risky), atRisk: true);
    final ifMissed = risky?.arriving == null
        ? null
        : planIfMissed(
            main.itinerary,
            others,
            main.itinerary.legs.indexOf(risky!.arriving!),
          );
    if (ifMissed != null) {
      return _table(
        context,
        [_mainLine(), _workingLine(ifMissed)],
        warning: warning,
        label: 'IF YOU MISS IT',
        hidden: others.length - 1,
      );
    }
    final ordered = otherPlans(group);
    final shown = ordered.take(SavedTripCard.maxPlanRows).toList();
    return _table(
      context,
      [
        _mainLine(),
        for (final (:plan, :summary) in shown) _plannedLine(plan, summary),
      ],
      warning: warning,
      // Under a warning, the other rows need saying what they are; on
      // their own, under Plan A, they are the rest of the table.
      label: warning == null ? null : 'OTHER PLANS',
      hidden: ordered.length - shown.length,
    );
  }

  Widget _broken(
    BuildContext context,
    PlanBreak broken,
    List<SavedTrip> others,
  ) {
    final working = plansThatStillWork(main.itinerary, others, now: now);
    final workingIds = {for (final option in working) option.plan.id};
    final recovery = this.recovery;
    return _table(
      context,
      [
        _mainLine(
          broken: broken,
          instead: soonestArriving(working, base: group.main),
        ),
        for (final option in working) _workingLine(option, withCost: false),
      ],
      // A plan the rider counted on doesn't just vanish: it says why, under
      // a heading of its own once others still work.
      lost: [
        for (final plan in others)
          if (!workingIds.contains(plan.id)) _lostLine(plan),
      ],
      lostLabel: working.isEmpty ? null : 'NO LONGER WORKS',
      warning: _Warning(text: breakMessage(broken, now: now), atRisk: false),
      label: working.isEmpty ? 'NO OTHER PLAN STILL WORKS' : 'STILL WORKS',
      footer: recovery == null
          ? null
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: recovery.onTap,
              child: Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 2),
                child: Text(
                  '${recovery.label} ›',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.accentOf(context),
                  ),
                ),
              ),
            ),
    );
  }

  /// Plan A's row. Once it broke on the day, the ride it breaks at is
  /// struck through, the rides after it faint, and its arrival struck
  /// through: the plan that still gets in soonest says when instead.
  _Line _mainLine({PlanBreak? broken, WorkingPlan? instead}) {
    final rides = _ridesOf(main);
    final at = broken?.cancelled ?? broken?.change?.departing;
    final missed = at == null ? -1 : rides.indexOf(at);
    return _Line(
      plan: main,
      rides: rides,
      missed: missed < 0 ? null : missed,
      faint: {
        if (missed >= 0)
          for (var i = missed + 1; i < rides.length; i++) i,
      },
      arrivalMissed: broken != null,
      instead: instead,
    );
  }

  /// A plan as planned: what it is for, and what it costs against A.
  _Line _plannedLine(SavedTrip plan, PlanSummary summary) {
    final mainRides = {
      for (final ride in _ridesOf(main)) GraphRide.keyOf(ride),
    };
    final rides = _ridesOf(plan);
    return _Line(
      plan: plan,
      rides: rides,
      faint: {
        for (final (i, ride) in rides.indexed)
          if (mainRides.contains(GraphRide.keyOf(ride))) i,
      },
      caption: summary.relation.wordingBesideRides,
      cost: summary.cost,
      leavesAsMain: _sameMinute(plan.departureTime, main.departureTime),
      arrivesAsMain: _sameMinute(plan.arrivalTime, main.arrivalTime),
      onTap: _opener(plan),
    );
  }

  /// A plan that still works: every place it can be boarded, latest
  /// first. The rides before the latest are faint: a rider switching
  /// there doesn't take them. [withCost] while Plan A still works: once it
  /// broke, there is no arrival of A's left to cost a plan against, and
  /// where to board needs the room.
  _Line _workingLine(WorkingPlan option, {bool withCost = true}) {
    final places = option.places;
    // The time and track kept together: a line breaks before them, not
    // inside them.
    final place = places.first;
    final when = boardingTime(place).replaceAll(' ', '\u00A0');
    final first = 'From ${place.boardingName} $when';
    // Worded as the detail's banner words it.
    final also = alsoBoardedText(option);
    final caption = also == null ? first : '$first, $also';
    final plan = option.plan;
    final rides = _ridesOf(plan);
    final boards = rides.indexOf(place.ride);
    return _Line(
      plan: plan,
      rides: rides,
      faint: {for (var i = 0; i < boards; i++) i},
      caption: caption,
      cost: withCost ? arrivalCost(main.arrivalTime, plan.arrivalTime) : null,
      leavesAsMain: _sameMinute(plan.departureTime, main.departureTime),
      arrivesAsMain: _sameMinute(plan.arrivalTime, main.arrivalTime),
      onTap: _opener(plan),
    );
  }

  /// A plan that no longer works, on the day: faint, and why.
  _Line _lostLine(SavedTrip plan) => _Line(
    plan: plan,
    rides: _ridesOf(plan),
    lost: true,
    caption:
        'No longer works · '
        '${whyNoLongerWorks(main.itinerary, plan, now: now)}',
    onTap: _opener(plan),
  );

  /// A hairline, then [label] over the rows under it.
  static Widget _heading(String label) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 12),
      Container(height: 1, color: AppColors.black.withValues(alpha: 0.08)),
      const SizedBox(height: 8),
      Text(label, style: _faint.copyWith(fontSize: 10, letterSpacing: 0.6)),
      const SizedBox(height: 2),
    ],
  );

  VoidCallback? _opener(SavedTrip plan) {
    final open = onOpenPlan;
    return open == null ? null : () => open(plan);
  }

  /// Plan A's row first, then [warning] about it, then the other rows
  /// under [label], then [lost] under [lostLabel]: every row on the same
  /// columns.
  Widget _table(
    BuildContext context,
    List<_Line> lines, {
    _Warning? warning,
    String? label,
    List<_Line> lost = const [],
    String? lostLabel,
    int hidden = 0,
    Widget? footer,
  }) {
    final all = [...lines, ...lost];
    final grid = _Grid.of(context, all);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _PlanRow(line: all.first, grid: grid, row: 0),
        ?warning,
        if (label != null) _heading(label),
        for (var row = 1; row < lines.length; row++)
          _PlanRow(line: all[row], grid: grid, row: row),
        if (lost.isNotEmpty && lostLabel != null) _heading(lostLabel),
        for (var row = lines.length; row < all.length; row++)
          _PlanRow(line: all[row], grid: grid, row: row),
        if (hidden > 0)
          Padding(
            padding: EdgeInsets.only(left: grid.ridesStart, top: 2),
            child: Text(
              hidden == 1 ? '1 more plan' : '$hidden more plans',
              style: _faint.copyWith(fontSize: 13),
            ),
          ),
        ?footer,
      ],
    );
  }
}

/// The plan's rides, in order: what its row shows.
List<Leg> _ridesOf(SavedTrip plan) => [
  for (final leg in plan.itinerary.legs)
    if (leg.isRide) leg,
];

/// To the minute shown: a plan leaving 30 s after Plan A leaves with it.
bool _sameMinute(DateTime a, DateTime b) => formatTime(a) == formatTime(b);

TextStyle get _faint => TextStyle(
  fontSize: 12,
  fontWeight: FontWeight.w500,
  color: AppColors.black.withValues(alpha: 0.55),
);

/// A time in its column: digits all one width, so the minutes line up.
/// Faint where it is Plan A's too, so the times that differ stand out.
TextStyle _timeStyle({bool faint = false}) => TextStyle(
  fontSize: 13,
  fontWeight: faint ? FontWeight.w500 : FontWeight.w600,
  color: AppColors.black.withValues(alpha: faint ? 0.4 : 0.85),
  fontFeatures: const [FontFeature.tabularFigures()],
);

/// What a ride or time shared with Plan A, or no longer taken, is drawn at.
const double _kFaintOpacity = 0.35;

/// The table's fixed columns, which the lines under the rows start past:
/// the plan's letter and its departure, and the gaps between columns.
const double _kLetter = 18;
const double _kLetterGap = 8;
const double _kTimeGap = 10;
const double _kRideGap = 4;

/// How small a badge may be scaled to fit its column; past that its name
/// is cut short instead, so what is left stays legible.
const double _kMinBadgeScale = 0.7;

/// One plan's row in the table, and what it says.
class _Line {
  const _Line({
    required this.plan,
    required this.rides,
    this.faint = const {},
    this.missed,
    this.caption,
    this.cost,
    this.lost = false,
    this.leavesAsMain = false,
    this.arrivesAsMain = false,
    this.arrivalMissed = false,
    this.instead,
    this.onTap,
  });

  final SavedTrip plan;

  /// Every ride of the plan, in order.
  final List<Leg> rides;

  /// Indexes into [rides] drawn faint: rides Plan A takes too, or rides a
  /// rider switching to this plan on the day no longer takes.
  final Set<int> faint;

  /// Index into [rides] of the ride the plan breaks at: struck through.
  final int? missed;

  /// What the plan is for, or where it can still be boarded.
  final String? caption;

  /// What choosing it costs against Plan A, "+30m", or where it ends
  /// instead.
  final String? cost;

  /// No longer works, on the day: the row faint, [caption] saying why.
  final bool lost;

  final bool leavesAsMain;
  final bool arrivesAsMain;

  /// Plan A's arrival, once Plan A broke: struck through.
  final bool arrivalMissed;

  /// Once Plan A broke, the plan still getting in soonest.
  final WorkingPlan? instead;

  /// Opens the plan; null for Plan A, which the card itself opens.
  final VoidCallback? onTap;

  /// The row read out as one: which plan, what for, when, and its rides.
  String get semanticsLabel {
    final arrives = formatTime(plan.arrivalTime);
    final instead = this.instead;
    final missedArrival = !arrivalMissed
        ? ''
        : instead == null
        ? ', likely missed'
        : ', likely missed, Plan ${instead.plan.letter} arrives '
              '${formatTime(instead.plan.arrivalTime)}';
    return [
      'Plan ${plan.letter}',
      ?caption,
      'leaves ${formatTime(plan.departureTime)}',
      'arrives $arrives$missedArrival',
      ?cost,
      if (rides.isNotEmpty) 'rides ${rides.map(_rideName).join(', ')}',
    ].join(', ');
  }
}

/// A ride's badge text; null when the feed names it nothing at all.
String? _rideLabel(Leg ride) =>
    ride.displayName ?? ride.routeShortName ?? ride.tripShortName;

String _rideName(Leg ride) => _rideLabel(ride) ?? ride.mode.toLowerCase();

/// The table's columns, worked out once for all its rows: the rides', from
/// [RideColumns], each as wide as its widest badge, and the times'. Every
/// row lays itself out from the same one, so the columns line up however
/// far apart the rows sit on the card.
class _Grid {
  _Grid._(this.columns, this.widths, this.timeWidth);

  factory _Grid.of(BuildContext context, List<_Line> lines) {
    final columns = RideColumns.align([for (final line in lines) line.rides]);
    final base = DefaultTextStyle.of(context).style;
    final scaler = MediaQuery.textScalerOf(context);
    double measure(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: base.merge(style)),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = painter.width.ceilToDouble();
      painter.dispose();
      return width;
    }

    final widths = List.filled(columns.count, 0.0);
    for (final (row, line) in lines.indexed) {
      for (final (i, ride) in line.rides.indexed) {
        final label = _rideLabel(ride);
        final width = label == null
            ? _RideBadge.iconWidth
            : measure(label, _RideBadge.textStyle) +
                  _RideBadge.padding.horizontal;
        final column = columns.slots[row][i];
        widths[column] = math.max(widths[column], width);
      }
    }
    // The bolder of the two weights a time comes in.
    return _Grid._(columns, widths, measure('00:00', _timeStyle()) + 1);
  }

  final RideColumns columns;

  /// Each ride column's width: its widest badge.
  final List<double> widths;

  final double timeWidth;

  /// Where a row's rides start, past its letter and departure: where the
  /// lines under the rows start too.
  double get ridesStart => _kLetter + _kLetterGap + timeWidth + _kTimeGap;

  /// The table in a row [width] wide: the times as wide as they need, and
  /// the rides fitted into the rest. Only past what large text on a narrow
  /// phone asks do the times give way too, so nothing runs off the card.
  _Fitted fit(double width) {
    const fixed = _kLetter + _kLetterGap + 2 * _kTimeGap;
    final time = math.min(timeWidth, math.max(0.0, (width - fixed) / 2));
    final room = math.max(0.0, width - fixed - 2 * time);
    final (:widths, :gap) = fitColumns(
      this.widths,
      room,
      gap: _kRideGap,
      minScale: _kMinBadgeScale,
    );
    return (time: time, rides: room, widths: widths, gap: gap);
  }
}

/// [_Grid] in one row's width: the times' column width, the rides' room,
/// and each ride column's width and the gap between them.
typedef _Fitted = ({
  double time,
  double rides,
  List<double> widths,
  double gap,
});

/// One plan's row: its letter, when it leaves, its rides in their columns
/// and when it gets in; then, under the rides, what it is for and what it
/// costs. Tapping it opens the plan.
class _PlanRow extends StatelessWidget {
  const _PlanRow({required this.line, required this.grid, required this.row});

  final _Line line;
  final _Grid grid;

  /// Which row of [grid] this is.
  final int row;

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      // The row's own width, the same for every row: they fit alike.
      child: LayoutBuilder(
        builder: (context, constraints) =>
            _content(context, grid.fit(constraints.maxWidth)),
      ),
    );
    final onTap = line.onTap;
    return Semantics(
      container: true,
      button: onTap != null,
      label: line.semanticsLabel,
      excludeSemantics: true,
      child: onTap == null
          ? content
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: content,
            ),
    );
  }

  Widget _content(BuildContext context, _Fitted fitted) {
    final line = this.line;
    Widget times = Row(
      children: [
        PlanLetterTag(letter: line.plan.letter ?? '', size: _kLetter),
        const SizedBox(width: _kLetterGap),
        _time(_departure(), fitted.time, Alignment.centerLeft),
        const SizedBox(width: _kTimeGap),
        SizedBox(width: fitted.rides, child: _rides(context, fitted)),
        const SizedBox(width: _kTimeGap),
        _time(_arrival(), fitted.time, Alignment.centerRight),
      ],
    );
    if (line.lost) times = Opacity(opacity: _kFaintOpacity, child: times);
    final caption = line.caption;
    final cost = line.cost;
    if (caption == null && cost == null) return times;
    final indent = _kLetter + _kLetterGap + fitted.time + _kTimeGap;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        times,
        Padding(
          padding: EdgeInsets.only(left: indent, top: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(caption ?? '', style: _faint)),
              if (cost != null) ...[
                const SizedBox(width: 8),
                // Never more than half: what the plan is for comes first.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: math.max(0, (fitted.rides + fitted.time) / 2),
                  ),
                  child: Text(
                    cost,
                    style: _faint.copyWith(fontWeight: FontWeight.w600),
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// A time in its column, [width] wide: shrunk only when the column is.
  static Widget _time(Widget text, double width, Alignment alignment) =>
      SizedBox(
        width: width,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: alignment,
          child: text,
        ),
      );

  Widget _departure() => Text(
    formatTime(line.plan.departureTime),
    style: _timeStyle(faint: line.leavesAsMain),
    maxLines: 1,
  );

  Widget _arrival() {
    final arrives = formatTime(line.plan.arrivalTime);
    if (!line.arrivalMissed) {
      return Text(
        arrives,
        style: _timeStyle(faint: line.arrivesAsMain),
        textAlign: TextAlign.right,
        maxLines: 1,
      );
    }
    final faded = AppColors.black.withValues(alpha: 0.4);
    return Text(
      arrives,
      style: _timeStyle(faint: true).copyWith(
        color: faded,
        decoration: TextDecoration.lineThrough,
        decorationColor: faded,
      ),
      textAlign: TextAlign.right,
      maxLines: 1,
    );
  }

  /// The rides in their columns, as [fitted]. Where the plan takes no ride
  /// in a column, the ride before carries on through it as a line: it
  /// covers what other plans change trains for.
  Widget _rides(BuildContext context, _Fitted fitted) {
    final widths = fitted.widths;
    final gap = fitted.gap;
    final slots = grid.columns.slots[row];
    final children = <Widget>[];
    for (final (i, column) in slots.indexed) {
      final from = i == 0 ? 0 : slots[i - 1] + 1;
      // From the last ride's badge, or the row's start, to this one's: the
      // gap after the last badge, then each column skipped and its gap.
      var skipped = i == 0 ? 0.0 : gap;
      for (var c = from; c < column; c++) {
        skipped += widths[c] + gap;
      }
      if (i > 0 && column > from) {
        children.add(_through(context, i - 1, skipped));
      } else if (skipped > 0) {
        children.add(SizedBox(width: skipped));
      }
      children.add(
        SizedBox(
          width: widths[column],
          child: _cell(i, natural: grid.widths[column], width: widths[column]),
        ),
      );
    }
    return Row(children: children);
  }

  /// Ride [i] carried on across [width], in its own colour, as faint as
  /// its badge.
  Widget _through(BuildContext context, int i, double width) {
    final ride = line.rides[i];
    final color = lineColor(ride.routeColor) ?? AppColors.accentOf(context);
    final faint = line.faint.contains(i) || line.missed == i;
    return Container(
      width: width,
      height: 2,
      color: color.withValues(alpha: faint ? _kFaintOpacity * 0.6 : 0.6),
    );
  }

  /// Ride [i]'s badge, as wide as its column's widest so a column reads
  /// as one, scaled down with the rest when the columns don't fit.
  Widget _cell(int i, {required double natural, required double width}) {
    Widget badge = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width / _kMinBadgeScale),
        child: _RideBadge(
          ride: line.rides[i],
          width: natural,
          struck: line.missed == i,
        ),
      ),
    );
    if (line.missed == i) return badge;
    if (line.faint.contains(i)) {
      badge = Opacity(opacity: _kFaintOpacity, child: badge);
    }
    return badge;
  }
}

/// A ride's line name in its colours, at [width].
class _RideBadge extends StatelessWidget {
  const _RideBadge({
    required this.ride,
    required this.width,
    this.struck = false,
  });

  final Leg ride;
  final double width;

  /// The ride the plan breaks at: see [RouteBadgePill.struck].
  final bool struck;

  static const TextStyle textStyle = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w600,
  );
  static const EdgeInsets padding = EdgeInsets.symmetric(
    horizontal: 6,
    vertical: 2,
  );

  /// A ride its feed names nothing: its mode's icon, in a badge.
  static const double iconWidth = 26;

  /// How far a struck ride's colour stands out from the card. It is text
  /// there, not a fill: a dark red line's name vanished on the dark theme.
  static const double _kStruckContrast = 4.5;

  @override
  Widget build(BuildContext context) {
    final routeColor = lineColor(ride.routeColor);
    final fill = routeColor ?? AppColors.accentOf(context);
    final background = struck
        ? ensureContrast(fill, AppColors.white, minRatio: _kStruckContrast)
        : fill;
    final foreground = routeColor == null
        ? AppColors.solidWhite
        : onLineColor(routeColor, ride.routeTextColor);
    final label = _rideLabel(ride);
    if (label == null) {
      return Container(
        width: width,
        padding: struck ? padding.subtract(const EdgeInsets.all(1)) : padding,
        decoration: BoxDecoration(
          color: struck ? background.withValues(alpha: 0.06) : background,
          borderRadius: BorderRadius.circular(RouteBadgePill.cornerRadius),
          border: struck
              ? Border.all(color: background.withValues(alpha: 0.5))
              : null,
        ),
        child: Icon(
          getLegIcon(ride.mode),
          size: 14,
          color: struck ? background : foreground,
        ),
      );
    }
    Widget pill(String label) => struck
        ? RouteBadgePill.struck(
            label: label,
            background: background,
            padding: padding,
            fontSize: textStyle.fontSize!,
            fontWeight: textStyle.fontWeight!,
            minWidth: width,
          )
        : RouteBadgePill(
            label: label,
            background: background,
            foreground: foreground,
            padding: padding,
            fontSize: textStyle.fontSize!,
            fontWeight: textStyle.fontWeight!,
            minWidth: width,
          );
    final number = lineNumberOf(label);
    if (number == null) return pill(label);
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(
            text: label,
            style: DefaultTextStyle.of(context).style.merge(textStyle),
          ),
          textDirection: TextDirection.ltr,
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final fits =
            painter.width + padding.horizontal <= constraints.maxWidth + 0.5;
        painter.dispose();
        return pill(fits ? label : number);
      },
    );
  }
}

/// What live data says about Plan A, under its rides on the card.
class _Warning extends StatelessWidget {
  const _Warning({required this.text, required this.atRisk});

  final String text;
  final bool atRisk;

  @override
  Widget build(BuildContext context) {
    final tint = atRisk ? AppColors.alertIcon : kMissedChangeColor;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            atRisk ? LucideIcons.triangleAlert : LucideIcons.octagonAlert,
            size: 16,
            color: tint,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.black.withValues(alpha: 0.8),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A single dot conveying how current the card's information is.
class _StatusDot extends StatelessWidget {
  const _StatusDot({
    required this.freshness,
    required this.isPast,
    required this.isCancelled,
    this.dayTint,
  });

  final ItineraryFreshness? freshness;
  final bool isPast;
  final bool isCancelled;

  /// On the day, Plan A's state: red when it breaks, amber when a change is
  /// at risk. The words are under the rides; the dot finds the card.
  final Color? dayTint;

  @override
  Widget build(BuildContext context) {
    if (isPast) return const SizedBox.shrink();

    final Color color;
    if (dayTint case final tint?) {
      color = tint;
    } else if (isCancelled) {
      color = AppColors.disrupted;
    } else if (freshness == ItineraryFreshness.live) {
      color = AppColors.accentOf(context);
    } else {
      // Not checked, or checked and nothing live came back: the times shown
      // are the planned ones, or the live ones last stored.
      color = AppColors.black.withValues(alpha: 0.25);
    }

    return Container(
      width: 8,
      height: 8,
      margin: const EdgeInsets.only(top: 6, left: 8),
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

/// The route badges for a trip, matching the treatment used in search
/// results so a saved trip reads the same as the card it was saved from.
class _LegBadges extends StatelessWidget {
  const _LegBadges({required this.legs});

  final List<Leg> legs;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final leg in legs)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                getLegIcon(leg.mode),
                size: 14,
                color: AppColors.black.withValues(alpha: 0.5),
              ),
              if (leg.displayName != null && leg.displayName!.isNotEmpty) ...[
                const SizedBox(width: 4),
                badge(context, leg),
              ],
            ],
          ),
      ],
    );
  }

  static Widget badge(BuildContext context, Leg leg) {
    final routeColor = lineColor(leg.routeColor);

    return RouteBadgePill(
      label: leg.displayName!,
      background: routeColor ?? AppColors.accentOf(context),
      foreground: routeColor == null
          ? AppColors.solidWhite
          : onLineColor(routeColor, leg.routeTextColor),
    );
  }
}
