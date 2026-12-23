import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/itinerary.dart';
import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../services/itinerary_refresh_service.dart';
import '../theme/app_colors.dart';
import '../theme/readable_text_scaler.dart';
import '../theme/text_formats.dart';
import '../utils/plan_places.dart';
import '../utils/station_names.dart';
import '../utils/still_works.dart';
import '../utils/journey_bars.dart';
import '../utils/journey_colors.dart';
import '../utils/itinerary_leg_utils.dart';
import '../utils/list_reorder.dart';
import '../utils/changeover.dart';
import '../utils/duration_formatter.dart';
import '../utils/time_utils.dart';
import '../utils/trip_plan_edits.dart';
import '../utils/trip_plan_summary.dart';
import 'custom_card.dart';
import 'draggable_rows.dart';
import 'group_heading.dart';
import 'icon_badge.dart';
import 'journey/journey_bars.dart';
import 'journey/place_pin.dart';
import 'plan_letter_tag.dart';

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
       onOpenMesh = null,
       onOrderPlans = null,
       onRemovePlan = null,
       recovery = null;

  /// A trip with plans: a row for each, Plan A first, their rides on one
  /// time axis between the times they leave and get in.
  SavedTripCard.plans({
    super.key,
    required TripGroup this.group,
    this.onTap,
    this.onLongPress,
    this.onOpenPlan,
    this.onOpenMesh,
    this.onOrderPlans,
    this.onRemovePlan,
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

  /// Opens the trip's plans in the Mesh.
  final VoidCallback? onOpenMesh;

  /// Puts the trip's plans in another order, the first being Plan A, once
  /// the row of `moved` was held and dragged. Completes once it is stored.
  final Future<void> Function(List<SavedTrip> plans, SavedTrip moved)?
  onOrderPlans;

  /// Removes a plan, its row dragged to the bin. Completes once it is stored.
  final Future<void> Function(SavedTrip plan)? onRemovePlan;

  /// The way out when Plan A breaks, shown under the plans that still work.
  final ({String label, VoidCallback onTap})? recovery;

  /// The clock, for tests; the real one when null.
  final DateTime? now;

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

  /// The trip as the rider just left its plans, until that is stored: a row
  /// let go of stays where it was dropped, or is gone.
  TripGroup? _edited;

  TripGroup? get _group => _edited ?? widget.group;
  SavedTrip get _trip => _group?.main ?? widget.trip;

  Future<void> _orderPlans(List<SavedTrip> order, SavedTrip plan) => _edit(
    (plans) => TripPlanEdits.orderPlans(plans, plan.group, [
      for (final p in order) p.id,
    ]),
    () => widget.onOrderPlans!(order, plan),
  );

  Future<void> _removePlan(SavedTrip plan) => _edit(
    (plans) => TripPlanEdits.remove(plans, plan.id),
    () => widget.onRemovePlan!(plan),
  );

  /// Shows [edit] done to the plans while [store] does it for good.
  Future<void> _edit(
    void Function(List<SavedTrip> plans) edit,
    Future<void> Function() store,
  ) async {
    final plans = List.of(_group!.plans);
    TripPlanEdits.apply(plans, edit);
    final edited = TripGroup.fromTrips(plans).single;
    setState(() => _edited = edited);
    try {
      await store();
    } finally {
      // Unless another edit was made since.
      if (mounted && identical(_edited, edited)) setState(() => _edited = null);
    }
  }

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
      _trip.itinerary.legs.any((leg) => leg.cancelled);

  @override
  Widget build(BuildContext context) {
    final trip = _trip;
    final accent = AppColors.accentOf(context);
    final group = _group;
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
                if (widget.onOpenMesh case final onOpenMesh?)
                  _CardButton(
                    icon: LucideIcons.route,
                    label: 'View in Mesh',
                    onTap: onOpenMesh,
                  ),
                // On every card: a long press alone is found by nobody.
                if (widget.onLongPress case final onMore?)
                  _CardButton(
                    icon: LucideIcons.ellipsis,
                    label: 'Manage this trip',
                    onTap: onMore,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (group != null && group.hasPlans) ...[
              _metaRow(
                context,
                isPast: isPast,
                // A past trip counts its other plans under its row.
                note: isPast ? null : '${group.plans.length} plans',
              ),
              const SizedBox(height: 6),
              _Plans(
                group: group,
                isPast: isPast,
                onOpenPlan: widget.onOpenPlan,
                onPastPlans: widget.onLongPress,
                onOrder: widget.onOrderPlans == null ? null : _orderPlans,
                onRemove: widget.onRemovePlan == null ? null : _removePlan,
                onHold: widget.onLongPress,
                recovery: widget.recovery,
                now: _now,
              ),
            ] else ...[
              _metaRow(context, isPast: isPast),
              if (trip.itinerary.legs.isNotEmpty) ...[
                const SizedBox(height: 10),
                // As the search results draw it, so that a saved trip reads
                // the same as the card it was saved from.
                TimedJourneyBars(itinerary: trip.itinerary),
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
          style: TextFormats.subheadlineMedium.copyWith(color: AppColors.black),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 2),
        Text(
          hasCustomLabel
              ? '${trip.fromName} → ${trip.toName}'
              : 'from ${trip.fromName}',
          style: TextFormats.footnote.copyWith(color: AppColors.muted),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  /// The day the trip leaves, with a [note] about it, and how long that is
  /// from now. The times are beside the bars below.
  Widget _metaRow(BuildContext context, {required bool isPast, String? note}) {
    final day = formatRelativeDay(_trip.departureTime, now: _now);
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
            [day, ?note].join(' · '),
            style: TextFormats.footnote.copyWith(
              color: AppColors.black.withValues(alpha: 0.7),
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        _relativeLabel(context, _trip, isPast: isPast),
      ],
    );
  }

  Widget _relativeLabel(
    BuildContext context,
    SavedTrip trip, {
    required bool isPast,
  }) {
    // One plan's cancelled ride doesn't cancel a trip with others: that it is
    // is said on Plan A's row.
    if (_isCancelled && _group?.hasPlans != true) {
      return Text(
        'Cancelled',
        style: TextFormats.footnote.copyWith(color: AppColors.disrupted),
      );
    }

    if (isPast) {
      return Text(
        'Completed',
        style: TextFormats.footnote.copyWith(color: AppColors.faint),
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
    final broken = switch (_group) {
      final group? => PlanBreak.of(group.main.itinerary) != null,
      null => false,
    };
    return Text(
      text,
      style: TextFormats.footnote.copyWith(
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
              style: TextFormats.footnote.copyWith(color: AppColors.muted),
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

/// An icon at the end of the card's head: the ⋯, which opens the same sheet
/// as a long press so that managing a trip's plans doesn't depend on knowing
/// about long presses, and the Mesh beside it.
class _CardButton extends StatelessWidget {
  const _CardButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 0, 8),
          child: Icon(
            icon,
            size: 20,
            color: AppColors.black.withValues(alpha: 0.5),
          ),
        ),
      ),
    );
  }
}

/// The trip's plans, Plan A first: a row each, with when it leaves, its
/// rides as bars and when it gets in. All bars stand on one time axis, so a
/// ride several plans take is in the same place on each of their rows, and
/// the times have columns of their own to be compared down the card. A
/// ride is a thin strip where the next bar up from it is the same one, past
/// plans with nothing at that time, so what differs stands out.
///
/// What live data says about Plan A goes under its bars, and the rows after
/// it are then the plans that still work. Nothing is compared with a plan in
/// a warning: the rider can't count on it.
///
/// They are in the order of their letters, which is the rider's: a row held
/// and dragged moves its plan, and the one at the top is Plan A. Dragged to
/// the bin at the bottom of the screen, it is removed.
///
/// Once one of them starts, or ends, somewhere else, a pin on every row says
/// where: its time is then not to be compared with another place's.
class _Plans extends StatelessWidget {
  const _Plans({
    required this.group,
    required this.isPast,
    required this.onOpenPlan,
    required this.onPastPlans,
    required this.onOrder,
    required this.onRemove,
    required this.onHold,
    required this.recovery,
    required this.now,
  });

  final TripGroup group;
  final bool isPast;
  final DateTime now;
  final ValueChanged<SavedTrip>? onOpenPlan;

  /// Opens the trip's sheet, from a past trip's "2 other plans".
  final VoidCallback? onPastPlans;

  /// See [SavedTripCard.onOrderPlans].
  final void Function(List<SavedTrip> plans, SavedTrip moved)? onOrder;

  /// See [SavedTripCard.onRemovePlan].
  final ValueChanged<SavedTrip>? onRemove;

  /// A row held but not dragged.
  final VoidCallback? onHold;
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
        : (text: atRiskMessage(risky), atRisk: true);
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
        [_mainLine(risky: risky), _workingLine(ifMissed, withCost: true)],
        warning: warning,
        label: 'IF YOU MISS IT',
        more: _plannedLines(
          [
            for (final plan in others)
              if (plan.id != ifMissed.plan.id) plan,
          ],
          above: [ifMissed.plan],
        ),
        moreLabel: 'OTHER PLANS',
      );
    }
    return _table(
      context,
      [
        _mainLine(risky: risky),
        // Under a warning, the first has no row to be compared with.
        ..._plannedLines(others, above: [if (warning == null) main]),
      ],
      warning: warning,
      // Under a warning, the other rows need saying what they are; on
      // their own, under Plan A, they are the rest of the table.
      label: warning == null ? null : 'OTHER PLANS',
    );
  }

  Widget _broken(
    BuildContext context,
    PlanBreak broken,
    List<SavedTrip> others,
  ) {
    final working = plansThatStillWork(main.itinerary, others, now: now)
      ..sort((a, b) => TripGroup.compareLetters(a.plan, b.plan));
    final workingIds = {for (final option in working) option.plan.id};
    final recovery = this.recovery;
    return _table(
      context,
      [
        _mainLine(
          broken: broken,
          instead: soonestArriving(working, base: group.main),
        ),
        for (final (i, option) in working.indexed)
          _workingLine(
            option,
            above: [for (final option in working.take(i)) option.plan],
          ),
      ],
      // A plan the rider counted on doesn't just vanish: it says why, under
      // a heading of its own once others still work.
      more: [
        for (final plan in others)
          if (!workingIds.contains(plan.id)) _lostLine(plan),
      ],
      moreLabel: working.isEmpty ? null : 'NO LONGER WORKS',
      warning: (text: breakMessage(broken, now: now), atRisk: false),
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
                  style: TextFormats.footnote.copyWith(
                    color: AppColors.accentOf(context),
                  ),
                ),
              ),
            ),
    );
  }

  /// Plan A's row, a [risky] change marked on it. Once it broke on the day,
  /// what comes after the break is faint: the rides after a cancelled one,
  /// which is red of itself, or from the one likely missed, the change to it
  /// marked. Its arrival is struck through: the plan that still gets in
  /// soonest says when instead.
  _Line _mainLine({
    PlanBreak? broken,
    WorkingPlan? instead,
    Changeover? risky,
  }) {
    final legs = main.itinerary.legs;
    final keys = legKeys(legs);
    int indexOf(Leg? leg) => leg == null ? -1 : legs.indexOf(leg);
    final cancelled = indexOf(broken?.cancelled);
    final missed = indexOf(broken?.change?.departing);
    final atRisk = indexOf(risky?.departing);
    return _Line(
      plan: main,
      look: JourneyBarLook(
        lost: cancelled >= 0
            ? keys.skip(cancelled + 1).toSet()
            : missed >= 0
            ? keys.skip(missed).toSet()
            : const {},
        missed: missed < 0 ? null : keys[missed],
        atRisk: atRisk < 0 ? null : keys[atRisk],
      ),
      arrivalMissed: broken != null,
      instead: instead,
    );
  }

  /// [plans] in rows under each other, the first under those of [above].
  List<_Line> _plannedLines(
    List<SavedTrip> plans, {
    required List<SavedTrip> above,
  }) => [
    for (final (i, plan) in plans.indexed)
      _plannedLine(plan, above: [...above, ...plans.take(i)]),
  ];

  /// A plan as planned, under the rows of [above]: its bars and times alone,
  /// what it is for only read out.
  _Line _plannedLine(SavedTrip plan, {required List<SavedTrip> above}) {
    final summary = summarizePlan(main, plan);
    return _Line(
      plan: plan,
      above: above,
      startsAt: _startOf(plan),
      endsAt: _endOf(plan),
      // Where it starts or ends is said with the times.
      purpose: startsElsewhere(main, plan)
          ? null
          : summary.relation.wordingBesideRides,
      cost: endsElsewhere(main, plan) ? null : summary.cost,
      onTap: _opener(plan),
    );
  }

  /// A plan that still works, with every place it can be boarded read out,
  /// latest first. Under the rows of [above]. [withCost] while Plan A still
  /// works: once it broke, there is no arrival of A's left to cost a plan
  /// against.
  _Line _workingLine(
    WorkingPlan option, {
    List<SavedTrip> above = const [],
    bool withCost = false,
  }) {
    final places = option.places;
    final place = places.first;
    final first = 'From ${place.boardingName} ${boardingTime(place)}';
    // Worded as the detail's banner words it.
    final also = alsoBoardedText(option);
    final plan = option.plan;
    return _Line(
      plan: plan,
      above: above,
      startsAt: _startOf(plan),
      endsAt: _endOf(plan),
      purpose: also == null ? first : '$first, $also',
      // An arrival somewhere else costs nothing against Plan A's.
      cost: withCost && !endsElsewhere(main, plan)
          ? arrivalCost(main.arrivalTime, plan.arrivalTime)
          : null,
      onTap: _opener(plan),
    );
  }

  /// A plan that no longer works, on the day: faint, and why read out.
  _Line _lostLine(SavedTrip plan) {
    final why =
        'No longer works · '
        '${whyNoLongerWorks(main.itinerary, plan, now: now)}';
    return _Line(
      plan: plan,
      startsAt: _startOf(plan),
      endsAt: _endOf(plan),
      lost: true,
      purpose: why,
      onTap: _opener(plan),
    );
  }

  /// Where [plan] starts, or ends, when that is not where Plan A does.
  String? _startOf(SavedTrip plan) =>
      startsElsewhere(main, plan) ? shortStationName(plan.fromName) : null;
  String? _endOf(SavedTrip plan) =>
      endsElsewhere(main, plan) ? shortStationName(plan.toName) : null;

  /// A hairline, then [label] over the rows under it.
  static Widget _heading(String label) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 12),
      Container(height: 1, color: AppColors.black.withValues(alpha: 0.08)),
      const SizedBox(height: 8),
      GroupHeading(label),
      const SizedBox(height: 2),
    ],
  );

  VoidCallback? _opener(SavedTrip plan) {
    final open = onOpenPlan;
    return open == null ? null : () => open(plan);
  }

  /// Plan A's row first, with the [warning] about it, then the other rows
  /// under [label], then [more] under [moreLabel]: every row on the same
  /// time axis.
  Widget _table(
    BuildContext context,
    List<_Line> lines, {
    ({String text, bool atRisk})? warning,
    String? label,
    List<_Line> more = const [],
    String? moreLabel,
    Widget? footer,
  }) {
    final all = [...lines, ...more];
    final grid = _Grid.of(context, all);
    Widget rowOf(int row) => _PlanRow(line: all[row], grid: grid, row: row);
    final rows = <({SavedTrip? plan, Widget child})>[
      (
        plan: main,
        child: warning == null
            ? rowOf(0)
            : _WarnedRow(
                row: rowOf(0),
                text: warning.text,
                atRisk: warning.atRisk,
                indent: grid.barsStart,
              ),
      ),
      if (label != null) (plan: null, child: _heading(label)),
      for (var row = 1; row < all.length; row++) ...[
        if (row == lines.length && moreLabel != null)
          (plan: null, child: _heading(moreLabel)),
        (plan: all[row].plan, child: rowOf(row)),
      ],
    ];
    final onOrder = this.onOrder;
    final onRemove = this.onRemove;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (onOrder == null || isPast)
          for (final row in rows) row.child
        else
          DraggableRows(
            rows: [
              for (final (i, row) in rows.indexed)
                DraggableRow(
                  key: ValueKey(row.plan?.id ?? i),
                  canMove: row.plan != null,
                  child: row.child,
                ),
            ],
            onHold: onHold,
            onRemove: onRemove == null
                ? null
                : (index) => onRemove(rows[index].plan!),
            onMove: (from, to) {
              // Among the plans: a heading between them is no place.
              final shown = [for (final row in rows) ?row.plan];
              final plan = rows[from].plan!;
              final rest = [for (final row in rows) row.plan]..removeAt(from);
              final place = rest.take(to).nonNulls.length;
              if (place == shown.indexOf(plan)) return;
              onOrder(
                reorderWithin(group.plans, shown, shown.indexOf(plan), place),
                plan,
              );
            },
          ),
        ?footer,
      ],
    );
  }
}

/// To the minute shown: a plan leaving 30 s after Plan A leaves with it.
bool _sameMinute(DateTime a, DateTime b) => formatTime(a) == formatTime(b);

const double _kLetter = 18;
const double _kLetterGap = 6;

/// One plan's row, and what it says.
class _Line {
  _Line({
    required this.plan,
    JourneyBarLook? look,
    List<SavedTrip> above = const [],
    this.startsAt,
    this.endsAt,
    this.purpose,
    this.cost,
    this.lost = false,
    this.arrivalMissed = false,
    this.instead,
    this.onTap,
  }) : _above = above,
       _look = look;

  final SavedTrip plan;
  final JourneyBarLook? _look;

  /// The plans in the rows above which this one is compared with, from the
  /// top down. Empty where there is none to compare it with.
  final List<SavedTrip> _above;

  late final List<JourneyBar> bars = journeyBarsOf(plan.itinerary);

  late final JourneyBarLook look =
      _look ??
      JourneyBarLook(
        strips: sharedWithAbove(bars, [
          for (final plan in _above) journeyBarsOf(plan.itinerary),
        ]),
      );

  /// What the plan is for, on the day where it can still be boarded or why it
  /// no longer works, and what it costs against Plan A. Only read out: text
  /// on the card is for the warning alone.
  final String? purpose;
  final String? cost;

  /// Where it starts, or ends, when that is not where Plan A does: only read
  /// out.
  final String? startsAt;
  final String? endsAt;

  /// No longer works, on the day: the row faint.
  final bool lost;

  /// Whether it leaves, or gets in, when the plan right above does.
  /// A time somewhere else is another one.
  bool get leavesAsAbove => switch (_above.lastOrNull) {
    final above? =>
      _sameMinute(plan.departureTime, above.departureTime) &&
          !startsElsewhere(above, plan),
    null => false,
  };
  bool get arrivesAsAbove => switch (_above.lastOrNull) {
    final above? =>
      _sameMinute(plan.arrivalTime, above.arrivalTime) &&
          !endsElsewhere(above, plan),
    null => false,
  };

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
    final rides = plan.itinerary.legs.where((leg) => leg.isRide);
    return [
      'Plan ${plan.letter}',
      ?purpose,
      if (startsAt case final place?) 'starts at $place',
      'leaves ${formatTime(plan.departureTime)}',
      if (endsAt case final place?) 'ends at $place',
      'arrives $arrives$missedArrival',
      ?cost,
      if (rides.isNotEmpty) 'rides ${rides.map(rideInWords).join(', ')}',
    ].join(', ');
  }
}

/// What the rows are laid out by, worked out once for all of them: the
/// width of the times' columns, and every plan's bars on one time axis. So
/// the rows line up however far apart they sit on the card.
class _Grid {
  _Grid._(
    this._lines,
    this._rows,
    this._marked,
    this._size,
    this.timeWidth, {
    required this.isStacked,
  });

  factory _Grid.of(BuildContext context, List<_Line> lines) {
    return _Grid._(
      lines,
      [
        for (final line in lines)
          [
            for (final bar in line.bars)
              _isNamed(bar, line.look) ? bar : bar.unnamed,
          ],
      ],
      {for (final line in lines) ...line.look.marked},
      JourneyBarSize.of(context),
      JourneyTime.widthIn(context),
      isStacked: isTextLarge(context),
    );
  }

  /// Whether [bar] says its name: a strip can't, and a ride no longer got to
  /// leaves its room to the others, but for the one that will be missed.
  static bool _isNamed(JourneyBar bar, JourneyBarLook look) =>
      !look.strips.contains(bar.key) &&
      (!look.lost.contains(bar.key) || bar.key == look.missed);

  final List<_Line> _lines;
  final List<List<JourneyBar>> _rows;

  /// Which place each row's plan starts and ends at, where that differs.
  late final List<PlaceMarks> _marks = placeMarksOf([
    for (final line in _lines) line.plan,
  ]);

  /// The least between a pin and the bar or the time beside it.
  static const double _pinToBar = 3;
  static const double _pinToTime = 2;

  /// The pins' part in larger text, whose bars are higher.
  double get pinScale => isStacked ? 1.5 : 1;

  PinRoom? get _pins {
    if (_marks.every((marks) => marks == kNoPlaceMarks)) return null;
    return PinRoom(
      times: [
        for (final (i, line) in _lines.indexed)
          (
            start: _marks[i].start == null
                ? null
                : minutesOf(line.plan.departureTime),
            end: _marks[i].end == null
                ? null
                : minutesOf(line.plan.arrivalTime),
          ),
      ],
      width: PlacePin.size.width * pinScale,
      gap: _pinToBar,
      // Into the space before the times, but where they are above.
      overhang: isStacked ? 0 : kJourneyTimeGap - _pinToTime,
    );
  }

  /// The rides with a mark in front of them, which needs room.
  final Set<String> _marked;
  final JourneyBarSize _size;
  final double timeWidth;

  /// The bars under the times rather than between them, for large text.
  final bool isStacked;

  (double, List<PlacedRow>)? _laidOut;

  double get barHeight => _size.height;

  /// Where a row's bars start, and the lines under it.
  double get barsStart =>
      isStacked ? 0 : _kLetter + _kLetterGap + timeWidth + kJourneyTimeGap;

  /// Row [row] in the [room] every row has for its bars.
  PlacedRow rowIn(double room, int row) {
    if (_laidOut case (final laidOutFor, final rows) when laidOutFor == room) {
      return rows[row];
    }
    final rows = layOutPlans(
      _rows,
      room,
      _size.widthOf,
      marked: _marked,
      pins: _pins,
    );
    _laidOut = (room, rows);
    return rows[row];
  }

  /// The pins of [placed], row [row].
  PlacedPin? startPinOf(PlacedRow placed, int row) =>
      switch ((_marks[row].start, placed.startPin)) {
        (final mark?, final middle?) => (
          mark: mark,
          middle: middle,
          isFaint: false,
        ),
        _ => null,
      };
  PlacedPin? endPinOf(PlacedRow placed, int row) =>
      switch ((_marks[row].end, placed.endPin)) {
        (final mark?, final middle?) => (
          mark: mark,
          middle: middle,
          isFaint: _lines[row].arrivalMissed,
        ),
        _ => null,
      };
}

/// One plan's row: its letter, when it leaves, its bars and when it gets
/// in. Tapping it opens the plan.
class _PlanRow extends StatelessWidget {
  const _PlanRow({required this.line, required this.grid, required this.row});

  final _Line line;
  final _Grid grid;

  /// Which row of [grid] this is.
  final int row;

  @override
  Widget build(BuildContext context) {
    Widget times = _times();
    if (line.lost) times = Opacity(opacity: kLostOpacity, child: times);
    final content = Padding(
      padding: EdgeInsets.symmetric(vertical: grid.isStacked ? 6 : 4),
      child: times,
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

  Widget _times() {
    final letter = PlanLetterTag.outlined(
      letter: line.plan.letter ?? '',
      size: _kLetter,
    );
    final departure = SizedBox(
      width: grid.timeWidth,
      child: JourneyTime(line.plan.departureTime, isFaint: line.leavesAsAbove),
    );
    final arrival = JourneyTime(
      line.plan.arrivalTime,
      isFaint: line.arrivesAsAbove,
      isMissed: line.arrivalMissed,
    );
    if (grid.isStacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              letter,
              const SizedBox(width: _kLetterGap),
              departure,
              const Spacer(),
              arrival,
            ],
          ),
          const SizedBox(height: 4),
          _bars(),
        ],
      );
    }
    return Row(
      children: [
        letter,
        const SizedBox(width: _kLetterGap),
        departure,
        const SizedBox(width: kJourneyTimeGap),
        Expanded(child: _bars()),
        const SizedBox(width: kJourneyTimeGap),
        SizedBox(
          width: grid.timeWidth,
          child: Align(alignment: Alignment.centerRight, child: arrival),
        ),
      ],
    );
  }

  Widget _bars() => LayoutBuilder(
    builder: (context, constraints) {
      final placed = grid.rowIn(constraints.maxWidth, row);
      return JourneyBarRow.compared(
        bars: placed.bars,
        height: grid.barHeight,
        look: line.look,
        startPin: grid.startPinOf(placed, row),
        endPin: grid.endPinOf(placed, row),
        pinScale: grid.pinScale,
      );
    },
  );
}

/// Plan A's [row] on the wash the app's warnings stand on, with what live
/// data says about it under its bars: the plan it is about and the warning
/// are one thing.
class _WarnedRow extends StatelessWidget {
  const _WarnedRow({
    required this.row,
    required this.text,
    required this.atRisk,
    required this.indent,
  });

  final Widget row;
  final String text;
  final bool atRisk;

  /// Where the bars start.
  final double indent;

  /// How far the wash reaches past the row, into the card's padding, so that
  /// the row stays in line with the others.
  static const double _bleed = 7;

  static const double _textContrast = 4.5;

  @override
  Widget build(BuildContext context) {
    final tint = atRisk ? AppColors.alertIcon : kMissedChangeColor;
    final wash = Color.alphaBlend(tint.withValues(alpha: 0.1), AppColors.white);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: -_bleed,
            right: -_bleed,
            top: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: wash,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 2, 0, 7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                row,
                Padding(
                  padding: EdgeInsets.only(left: indent),
                  child: Text(
                    text,
                    style: TextFormats.caption.copyWith(
                      color: ensureContrast(
                        tint,
                        wash,
                        minRatio: _textContrast,
                      ),
                    ),
                  ),
                ),
              ],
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
