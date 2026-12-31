import 'dart:async';

import 'package:flutter/widgets.dart';

import '../theme/ui_icons.dart';
import '../models/itinerary.dart';
import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../theme/app_colors.dart';
import '../theme/readable_text_scaler.dart';
import '../theme/text_formats.dart';
import '../utils/plan_places.dart';
import '../utils/station_names.dart';
import '../utils/still_works.dart';
import '../utils/journey_bars.dart';
import '../utils/journey_colors.dart';
import '../utils/journey_trouble.dart';
import '../utils/list_reorder.dart';
import '../utils/one_train.dart';
import '../utils/duration_formatter.dart';
import '../utils/time_utils.dart';
import '../utils/plan_parts.dart';
import '../utils/trip_plan_edits.dart';
import '../utils/trip_plan_summary.dart';
import '../utils/trip_ways.dart';
import 'custom_card.dart';
import 'draggable_rows.dart';
import 'group_heading.dart';
import 'journey/journey_bars.dart';
import 'journey/place_pin.dart';
import 'plan_letter_tag.dart';
import 'trip_route.dart';

/// How long either side of departure a trip reads "Departing now".
const int _kDepartingSeconds = 60;

/// One entry in a list of saved trips.
///
/// Shows where the trip goes, when it leaves and how long that is from now,
/// plus how much the app currently knows about it — a saved trip is always
/// a snapshot, so saying nothing about its freshness would be a claim in
/// itself.
class SavedTripCard extends StatefulWidget {
  /// A trip as the results draw it, for as long as it has one plan and all is
  /// well. Else a row for each plan, Plan A first, their rides on one time axis
  /// between the times they leave and get in.
  const SavedTripCard({
    super.key,
    required this.group,
    this.onTap,
    this.onLongPress,
    this.onOpenPlan,
    this.onOpenMesh,
    this.onOrderPlans,
    this.onRemovePlan,
    this.margin,
    this.recovery,
    this.now,
  });

  /// The trip's plans; just the one for a trip saved on its own.
  final TripGroup group;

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

  final EdgeInsetsGeometry? margin;

  @override
  State<SavedTripCard> createState() => _SavedTripCardState();
}

class _SavedTripCardState extends State<SavedTripCard> {
  Timer? _countdownTicker;

  /// The trip as the rider just left its plans, until that is stored: a row
  /// let go of stays where it was dropped, or is gone.
  TripGroup? _edited;

  TripGroup get _group => _edited ?? widget.group;
  SavedTrip get _trip => _group.main;

  Future<void> _orderPlans(List<SavedTrip> order, SavedTrip plan) => _edit(
    (plans) => TripPlanEdits.orderPlans(plans, plan.group, [
      for (final p in order) p.id,
    ]),
    () => widget.onOrderPlans!(order, plan),
  );

  /// Where the rider is asked what of it is to go, its row stays until they
  /// have said.
  Future<void> _removePlan(SavedTrip plan) =>
      PlanRemoval.of(_group.plans, plan).asks
      ? widget.onRemovePlan!(plan)
      : _edit(
          (plans) => TripPlanEdits.remove(plans, plan.id),
          () => widget.onRemovePlan!(plan),
        );

  /// Shows [edit] done to the plans while [store] does it for good.
  Future<void> _edit(
    void Function(List<SavedTrip> plans) edit,
    Future<void> Function() store,
  ) async {
    final plans = List.of(_group.plans);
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

  // Of Plan A, from its stored live times.
  JourneyTrouble get _trouble => JourneyTrouble.of(
    _trip.itinerary,
    now: _now,
    takenAnyway: _trip.ridesTakenAnyway,
  );
  bool get _isBroken => _trouble.broken != null;
  bool get _hasTightChange => _trouble.tight.isNotEmpty;

  /// Something on it is cancelled, a shared bike to its first train too: no
  /// ride to break at, so nothing else on the card has it in words.
  bool get _isCancelled => _trip.itinerary.legs.any((leg) => leg.cancelled);

  /// The dot's colour: null when nothing is wrong.
  Color? get _tint => _isBroken
      ? kMissedChangeColor
      : _hasTightChange
      ? AppColors.alertIcon
      : _isCancelled
      ? AppColors.disrupted
      : null;

  DateTime get _now => widget.now ?? DateTime.now();

  @override
  Widget build(BuildContext context) {
    final trip = _trip;
    final group = _group;
    // A trip with plans is over once its last plan is: the rider may have
    // taken any of them.
    final isPast = group.isPastAt(_now);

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
                Expanded(child: _heading(trip)),
                if (!isPast) _StatusDot(tint: _tint),
                if (widget.onOpenMesh case final onOpenMesh?)
                  _CardButton(
                    icon: UiIcons.mesh,
                    label: 'View in Mesh',
                    onTap: onOpenMesh,
                  ),
                // On every card: a long press alone is found by nobody.
                if (widget.onLongPress case final onMore?)
                  _CardButton(
                    icon: UiIcons.more,
                    label: 'Manage this trip',
                    onTap: onMore,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            _metaRow(
              context,
              isPast: isPast,
              note: group.hasPlans ? '${group.plans.length} plans' : null,
            ),
            if (group.hasPlans ||
                !isPast && (_isBroken || _hasTightChange)) ...[
              const SizedBox(height: 6),
              _Plans(
                group: group,
                isPast: isPast,
                onOpenPlan: widget.onOpenPlan,
                onOrder: widget.onOrderPlans == null ? null : _orderPlans,
                onRemove: widget.onRemovePlan == null ? null : _removePlan,
                onHold: widget.onLongPress,
                recovery: widget.recovery,
                now: _now,
              ),
            ] else if (trip.itinerary.legs.isNotEmpty) ...[
              const SizedBox(height: 10),
              // As the search results draw it, so that a saved trip reads
              // the same as the card it was saved from.
              TimedJourneyBars(itinerary: trip.itinerary),
            ],
          ],
        ),
      ),
    );
  }

  /// The rider's own name for the trip with where it goes under it; without
  /// one, where it goes is the title.
  Widget _heading(SavedTrip trip) {
    final name = trip.label?.trim() ?? '';
    final title = TextFormats.calloutMedium.copyWith(color: AppColors.black);
    TripRoute route(TextStyle style) =>
        TripRoute(from: trip.fromName, to: trip.toName, style: style);

    return Padding(
      // Inside the row: the buttons beside a title of one line are taller
      // than it, and space under the row would add to that.
      padding: const EdgeInsets.only(bottom: 4),
      child: name.isEmpty
          ? route(title)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                route(TextFormats.footnote.copyWith(color: AppColors.muted)),
              ],
            ),
    );
  }

  /// The day the trip is on, with a [note] about it, and how long until it
  /// leaves. The times are beside the bars below.
  Widget _metaRow(BuildContext context, {required bool isPast, String? note}) {
    final day = formatRelativeDay(
      _trip.departureTime,
      tz: _trip.departureTz,
      end: _trip.arrivalTime,
      endTz: _trip.arrivalTz,
      now: _now,
    );
    return Row(
      children: [
        Icon(
          UiIcons.date,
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
    if (isPast) {
      return Text(
        'Completed',
        style: TextFormats.footnote.copyWith(color: AppColors.faint),
      );
    }

    final isBroken = _isBroken;
    if (_isCancelled && !isBroken && !_group.hasPlans) {
      return Text(
        'Cancelled',
        style: TextFormats.footnote.copyWith(color: AppColors.disrupted),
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
    return Text(
      text,
      style: TextFormats.footnote.copyWith(
        color: isBroken
            ? AppColors.black.withValues(alpha: 0.6)
            : AppColors.accentOf(context),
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
/// a warning: the rider can't count on it. Once the trip is over nothing is
/// warned of, and every plan is there as it was planned.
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
    // Over: the rider may have taken any of them, and what the last check
    // warned of no longer matters.
    if (isPast) {
      return _table(context, [
        _mainLine(),
        ..._plannedLines(others, above: [main]),
      ]);
    }
    // From the stored live times: what the last check found.
    final trouble = JourneyTrouble.of(
      main.itinerary,
      now: now,
      takenAnyway: main.ridesTakenAnyway,
    );
    if (trouble.broken case final broken?) {
      return _broken(context, broken, others);
    }
    final risky = trouble.tight.firstOrNull;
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
        [_mainLine(trouble), _workingLine(ifMissed, withCost: true)],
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
        _mainLine(trouble),
        // Under a warning, the first has no row to be compared with.
        ..._plannedLines(others, above: [if (warning == null) main]),
      ],
      warning: warning,
      // Under a warning, the other rows need saying what they are; on
      // their own, under Plan A, they are the rest of the table.
      label: warning == null || others.isEmpty ? null : 'OTHER PLANS',
    );
  }

  Widget _broken(
    BuildContext context,
    PlanBreak broken,
    List<SavedTrip> others,
  ) {
    final trip = TripWays(group.plans, open: main.itinerary, openAs: main);
    final working = plansThatStillWork(trip, now: now)
      ..sort((a, b) => TripGroup.compareLetters(a.plan, b.plan));
    final workingIds = {for (final option in working) option.plan.id};
    final stillMade = soonestArrival(trip, now: now);
    final recovery = this.recovery;
    return _table(
      context,
      [
        _mainLine(
          JourneyTrouble.of(
            main.itinerary,
            now: now,
            takenAnyway: main.ridesTakenAnyway,
            instead: stillMade,
          ),
          stillMade,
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
          if (!workingIds.contains(plan.id)) _lostLine(plan, trip),
      ],
      moreLabel: working.isEmpty ? null : 'NO LONGER WORKS',
      warning: (
        text: [
          breakMessage(broken, now: now),
          ?stillMadeMessage(stillMade),
        ].join(' '),
        atRisk: false,
      ),
      label: others.isEmpty
          ? null
          : working.isEmpty
          ? 'NO OTHER PLAN STILL WORKS'
          : 'STILL WORKS',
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

  /// Plan A's row, with its [trouble] marked on it. Once it broke on the day,
  /// what comes after the break is faint: the rides after a cancelled one,
  /// which is red of itself, or from the one likely missed, the change to it
  /// marked. Its arrival is struck through: the way that still gets in soonest
  /// ([instead]) says when instead. Where that comes back on to Plan A, the
  /// rides from there on, and the arrival, hold.
  _Line _mainLine([
    JourneyTrouble trouble = JourneyTrouble.none,
    WorkingWay? instead,
  ]) {
    final legs = main.itinerary.legs;
    final keys = legKeys(legs);
    String? keyOf(Leg? leg) => leg == null ? null : keys[legs.indexOf(leg)];
    final broken = trouble.broken;
    return _Line(
      plan: main,
      look: JourneyBarLook(
        lost: {
          for (final (i, leg) in legs.indexed)
            if (trouble.lost.contains(leg)) keys[i],
        },
        missed: keyOf(broken?.change?.departing),
        atRisk: broken == null
            ? keyOf(trouble.tight.firstOrNull?.departing)
            : null,
      ),
      arrivalMissed: trouble.isArrivalLost,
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
    final where = boardingText(place);
    final isWhole = place.leavesAnyTime && !place.onArrival;
    final first = isWhole ? where : 'From $where';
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
  _Line _lostLine(SavedTrip plan, TripWays trip) {
    final why = whyNoLongerWorks(trip, plan, now: now);
    return _Line(
      plan: plan,
      startsAt: _startOf(plan),
      endsAt: _endOf(plan),
      lost: true,
      purpose: 'No longer works · $why',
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

const double _kLetter = 18;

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

  late final JourneyBarLook look = _look ?? JourneyBarLook(strips: _shared());

  /// The keys of [bars] a row above has in full, on whichever trip id.
  Set<String> _shared() {
    final [_, ...above] = withOneIdPerTrain([
      plan.itinerary,
      for (final plan in _above) plan.itinerary,
    ]);
    return sharedWithAbove(bars, [
      for (final journey in above) journeyBarsOf(journey),
    ]);
  }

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

  /// Whether it leaves, or gets in, when the plan right above does, to the
  /// minute shown: one leaving 30 s after Plan A leaves with it.
  /// A time somewhere else is another one.
  bool get leavesAsAbove => switch (_above.lastOrNull) {
    final above? =>
      isSameMinute(plan.departureTime, above.departureTime) &&
          !startsElsewhere(above, plan),
    null => false,
  };
  bool get arrivesAsAbove => switch (_above.lastOrNull) {
    final above? =>
      isSameMinute(plan.arrivalTime, above.arrivalTime) &&
          !endsElsewhere(above, plan),
    null => false,
  };

  /// Plan A's arrival, once Plan A broke: struck through.
  final bool arrivalMissed;

  /// Once Plan A broke, the way still getting in soonest.
  final WorkingWay? instead;

  /// Opens the plan; null for Plan A, which the card itself opens.
  final VoidCallback? onTap;

  /// The row read out as one: which plan, what for, when, and its rides.
  String get semanticsLabel {
    final arrives = formatTime(plan.arrivalTime, tz: plan.arrivalTz);
    final instead = this.instead;
    final insteadAt = instead == null
        ? null
        : formatTime(instead.arrives, tz: instead.way.itinerary.endTz);
    final missedArrival = !arrivalMissed
        ? ''
        : instead == null
        ? ', likely missed'
        : switch (instead.way.plan) {
            final plan? =>
              ', likely missed, Plan ${plan.letter} arrives $insteadAt',
            null => ', likely missed, still possible $insteadAt',
          };
    final rides = plan.itinerary.legs.where((leg) => leg.isRide);
    final letter = plan.letter;
    return [
      if (letter != null) 'Plan $letter',
      ?purpose,
      if (startsAt case final place?) 'starts at $place',
      '${letter == null ? 'Leaves' : 'leaves'} '
          '${formatTime(plan.departureTime, tz: plan.departureTz)}',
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
      JourneyTime.widthIn(context, [
        for (final _Line(:plan) in lines) ...[
          (at: plan.departureTime, tz: plan.departureTz),
          (at: plan.arrivalTime, tz: plan.arrivalTz),
        ],
      ]),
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
  double get barsStart => isStacked
      ? 0
      : (_hasLetters ? _kLetter + kPlanLetterGap : 0) +
            timeWidth +
            kJourneyTimeGap;

  /// Not on a trip of one plan.
  bool get _hasLetters => _lines.first.plan.letter != null;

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
    final letter = [
      if (line.plan.letter case final letter?) ...[
        PlanLetterTag.outlined(letter: letter, size: _kLetter),
        const SizedBox(width: kPlanLetterGap),
      ],
    ];
    final besideBars = grid.isStacked ? null : grid.barHeight;
    final departure = JourneyTime(
      line.plan.departureTime,
      tz: line.plan.departureTz,
      isFaint: line.leavesAsAbove,
      besideBars: besideBars,
    );
    final arrival = JourneyTime(
      line.plan.arrivalTime,
      tz: line.plan.arrivalTz,
      besideBars: besideBars,
      isFaint: line.arrivesAsAbove,
      isMissed: line.arrivalMissed,
    );
    if (grid.isStacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          JourneyTimesRow(
            leading: letter,
            departure: departure,
            arrival: arrival,
          ),
          const SizedBox(height: 4),
          _bars(),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final piece in letter)
          SizedBox(
            height: grid.barHeight,
            child: Center(widthFactor: 1, child: piece),
          ),
        SizedBox(
          width: grid.timeWidth,
          child: Align(alignment: Alignment.topLeft, child: departure),
        ),
        const SizedBox(width: kJourneyTimeGap),
        Expanded(child: _bars()),
        const SizedBox(width: kJourneyTimeGap),
        SizedBox(
          width: grid.timeWidth,
          child: Align(alignment: Alignment.topRight, child: arrival),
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

/// Finds the card with something wrong among the others: red where Plan A
/// breaks, amber where a change is at risk. The words are under the rides.
class _StatusDot extends StatelessWidget {
  const _StatusDot({required this.tint});

  /// Null while nothing is wrong.
  final Color? tint;

  @override
  Widget build(BuildContext context) => Container(
    width: 8,
    height: 8,
    margin: const EdgeInsets.only(top: 6, left: 8),
    decoration: BoxDecoration(
      color: tint ?? AppColors.black.withValues(alpha: 0.25),
      shape: BoxShape.circle,
    ),
  );
}
