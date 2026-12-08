import 'dart:async';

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
import '../utils/leg_helper.dart';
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

  /// A trip with plans: Plan A as the card, then a row for each other plan
  /// with what it is for and what it costs.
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
            _metaRow(context, trip, isPast: isPast),
            if (trip.itinerary.legs.isNotEmpty) ...[
              const SizedBox(height: 10),
              _LegBadges(legs: trip.itinerary.legs),
            ],
            if (group != null && group.hasPlans)
              if (isPast)
                _PastPlans(
                  count: group.plans.length - 1,
                  onTap: widget.onLongPress,
                )
              else
                _OtherPlans(
                  group: group,
                  onOpenPlan: widget.onOpenPlan,
                  recovery: widget.recovery,
                  now: _now,
                ),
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
        if (widget.group?.hasPlans ?? false)
          const PlanLetterTag(letter: kMainPlanLetter, size: 18)
        else
          Icon(
            LucideIcons.clock,
            size: 14,
            color: AppColors.black.withValues(alpha: 0.5),
          ),
        const SizedBox(width: 6),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: '$leaves – '),
                ..._arrivalSpans(arrives, isPast: isPast),
              ],
            ),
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

  /// Plan A's arrival; once A broke on the day, struck through and followed
  /// by when the plan that still works gets in, as the detail shows it.
  List<InlineSpan> _arrivalSpans(String arrives, {required bool isPast}) {
    final group = widget.group;
    if (group == null || !group.hasPlans || isPast) {
      return [TextSpan(text: arrives)];
    }
    final main = group.main.itinerary;
    if (PlanBreak.of(main) == null) return [TextSpan(text: arrives)];
    final instead = soonestArriving(
      plansThatStillWork(main, group.plans.skip(1), now: _now),
    );
    final faded = AppColors.black.withValues(alpha: 0.4);
    return [
      TextSpan(
        text: arrives,
        semanticsLabel: '$arrives, likely missed',
        style: TextStyle(
          color: faded,
          decoration: TextDecoration.lineThrough,
          decorationColor: faded,
        ),
      ),
      if (instead != null) ...[
        TextSpan(
          text: ' ${formatTime(instead.plan.arrivalTime)} ',
          semanticsLabel:
              ', Plan ${instead.plan.letter} arrives '
              '${formatTime(instead.plan.arrivalTime)}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: ExcludeSemantics(
            child: PlanLetterTag(letter: instead.plan.letter ?? '', size: 14),
          ),
        ),
      ],
    ];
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

/// The plans besides A, each as a two-line row: what it is for, then its
/// rides, times and what choosing it costs.
class _OtherPlans extends StatelessWidget {
  const _OtherPlans({
    required this.group,
    required this.onOpenPlan,
    required this.recovery,
    required this.now,
  });

  final TripGroup group;
  final DateTime now;
  final ValueChanged<SavedTrip>? onOpenPlan;
  final ({String label, VoidCallback onTap})? recovery;

  static TextStyle get _faint => TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w500,
    color: AppColors.black.withValues(alpha: 0.55),
  );

  @override
  Widget build(BuildContext context) {
    final main = group.main;
    final others = group.plans.skip(1).toList();
    // From the stored live times: what the last check found.
    if (PlanBreak.of(main.itinerary) case final broken?) {
      return _broken(context, broken, others, now);
    }
    final risky = changeoversOf(
      buildDisplayLegs(main.itinerary.legs),
    ).where((c) => c.isAtRisk).firstOrNull;
    final ifMissed = risky?.arriving == null
        ? null
        : planIfMissed(
            main.itinerary,
            others,
            main.itinerary.legs.indexOf(risky!.arriving!),
          );
    if (risky != null && ifMissed != null) {
      return _section(
        warning: _Warning(text: atRiskMessage(risky), atRisk: true),
        label: 'IF YOU MISS IT',
        rows: [_workingRow(ifMissed)],
        hidden: others.length - 1,
      );
    }
    final ordered = otherPlans(group);
    final shown = ordered.take(SavedTripCard.maxPlanRows).toList();
    return _section(
      warning: risky == null
          ? null
          : _Warning(text: atRiskMessage(risky), atRisk: true),
      label: 'OTHER PLANS',
      rows: [
        for (final (:plan, :summary) in shown)
          _PlanRow(
            plan: plan,
            role: summary.relation.wordingBesideRides,
            rides: summary.rides,
            times: summary.cost == null
                ? summary.times
                : '${summary.times} · ${summary.cost}',
            onTap: onOpenPlan == null ? null : () => onOpenPlan!(plan),
          ),
      ],
      hidden: ordered.length - shown.length,
    );
  }

  Widget _broken(
    BuildContext context,
    PlanBreak broken,
    List<SavedTrip> others,
    DateTime now,
  ) {
    final working = plansThatStillWork(main, others, now: now);
    final workingIds = {for (final option in working) option.plan.id};
    final recovery = this.recovery;
    return _section(
      warning: _Warning(text: breakMessage(broken, now: now), atRisk: false),
      label: working.isEmpty ? 'NO OTHER PLAN STILL WORKS' : 'STILL WORKS',
      rows: [
        for (final option in working) _workingRow(option),
        // A plan the rider counted on doesn't just vanish: it says why.
        for (final plan in others)
          if (!workingIds.contains(plan.id))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Plan ${plan.letter} no longer works · '
                '${whyNoLongerWorks(main, plan, now: now)}',
                style: _faint.copyWith(fontSize: 13),
              ),
            ),
      ],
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

  Itinerary get main => group.main.itinerary;

  /// A plan that still works: every place it can be boarded, latest first,
  /// then when it gets in.
  /// A plan that still works, as the detail's banner says it too: where
  /// and when it is boarded first, then any other place to board it.
  Widget _workingRow(WorkingPlan option) {
    final first = option.places.first;
    return _PlanRow(
      plan: option.plan,
      role: 'From ${first.stationName}',
      rides: [first.ride],
      // The role line names the station, so this one doesn't again.
      times:
          '${boardingTime(first)} · arr '
          '${formatTime(option.plan.arrivalTime)}',
      note: alsoBoardedText(option),
      onTap: onOpenPlan == null ? null : () => onOpenPlan!(option.plan),
    );
  }

  Widget _section({
    required _Warning? warning,
    required String label,
    required List<Widget> rows,
    int hidden = 0,
    Widget? footer,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ?warning,
      const SizedBox(height: 12),
      Container(height: 1, color: AppColors.black.withValues(alpha: 0.08)),
      const SizedBox(height: 8),
      Text(label, style: _faint.copyWith(fontSize: 10, letterSpacing: 0.6)),
      ...rows,
      if (hidden > 0)
        Padding(
          padding: const EdgeInsets.only(left: 30, top: 2),
          child: Text(
            hidden == 1 ? '1 more plan' : '$hidden more plans',
            style: _faint.copyWith(fontSize: 13),
          ),
        ),
      ?footer,
    ],
  );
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

class _PlanRow extends StatelessWidget {
  const _PlanRow({
    required this.plan,
    required this.role,
    required this.rides,
    required this.times,
    this.note,
    this.onTap,
  });

  final SavedTrip plan;
  final String role;
  final List<Leg> rides;
  final String times;

  /// A quieter line under the rest, such as other places to board it.
  final String? note;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PlanLetterTag(letter: plan.letter ?? '', size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    role,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.black.withValues(alpha: 0.7),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (final leg in rides)
                        if (leg.displayName?.isNotEmpty ?? false)
                          _LegBadges.badge(context, leg),
                      Text(times, style: _OtherPlans._faint),
                    ],
                  ),
                  if (note case final note?) ...[
                    const SizedBox(height: 3),
                    Text(note, style: _OtherPlans._faint),
                  ],
                ],
              ),
            ),
          ],
        ),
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
