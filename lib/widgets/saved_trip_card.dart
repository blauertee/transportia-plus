import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../services/itinerary_refresh_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../theme/readable_text_scaler.dart';
import '../theme/text_formats.dart';
import '../utils/still_works.dart';
import '../utils/journey_bars.dart';
import '../utils/journey_colors.dart';
import '../utils/itinerary_leg_utils.dart';
import '../utils/changeover.dart';
import '../utils/duration_formatter.dart';
import '../utils/time_utils.dart';
import '../utils/trip_plan_relations.dart';
import '../utils/trip_plan_summary.dart';
import 'custom_card.dart';
import 'group_heading.dart';
import 'icon_badge.dart';
import 'journey/journey_bars.dart';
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

  /// The way out when Plan A breaks, shown under the plans that still work.
  final ({String label, VoidCallback onTap})? recovery;

  /// The clock, for tests; the real one when null.
  final DateTime? now;

  /// Rows shown for the plans besides A; the rest are counted.
  static const int maxPlanRows = 3;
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
    final day = formatRelativeDay(widget.trip.departureTime, now: _now);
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
        _relativeLabel(context, widget.trip, isPast: isPast),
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
    final broken = switch (widget.group) {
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
/// the times have columns of their own to be compared down the card. What a
/// plan shares with Plan A is a thin strip, so what differs stands out.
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
        [_mainLine(), _workingLine(ifMissed, withCost: true)],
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
        for (final option in working) _workingLine(option),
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
                  style: TextFormats.footnote.copyWith(
                    color: AppColors.accentOf(context),
                  ),
                ),
              ),
            ),
    );
  }

  /// Plan A's row. Once it broke on the day, the ride it breaks at is
  /// struck through, the rides after it gone, and its arrival struck
  /// through: the plan that still gets in soonest says when instead.
  _Line _mainLine({PlanBreak? broken, WorkingPlan? instead}) {
    final legs = main.itinerary.legs;
    final keys = legKeys(legs);
    final at = broken?.cancelled ?? broken?.change?.departing;
    final missed = at == null ? -1 : legs.indexOf(at);
    return _Line(
      plan: main,
      look: JourneyBarLook(
        struck: missed < 0 ? null : keys[missed],
        gone: missed < 0 ? const {} : keys.skip(missed + 1).toSet(),
      ),
      arrivalMissed: broken != null,
      instead: instead,
    );
  }

  /// A plan as planned: what it shares with Plan A, and in words only what
  /// its bars can't show, that it starts or ends somewhere else.
  _Line _plannedLine(SavedTrip plan, PlanSummary summary) {
    final elsewhere = [
      if (summary.relation.role == PlanRole.elsewhere) summary.relation.wording,
      if (endsElsewhere(main, plan)) summary.cost!,
    ].join(' ');
    return _Line(
      plan: plan,
      look: JourneyBarLook(strips: journeyKeys(main.itinerary.legs)),
      caption: elsewhere.isEmpty
          ? null
          : '${elsewhere[0].toUpperCase()}${elsewhere.substring(1)}',
      purpose: summary.relation.wordingBesideRides,
      cost: summary.cost,
      leavesAsMain: _sameMinute(plan.departureTime, main.departureTime),
      arrivesAsMain: _sameMinute(plan.arrivalTime, main.arrivalTime),
      onTap: _opener(plan),
    );
  }

  /// A plan that still works: every place it can be boarded, latest
  /// first. The rides before the latest are strips: a rider switching
  /// there doesn't take them. [withCost] while Plan A still works: once it
  /// broke, there is no arrival of A's left to cost a plan against.
  _Line _workingLine(WorkingPlan option, {bool withCost = false}) {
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
    final legs = plan.itinerary.legs;
    final before = legs.take(math.max(0, legs.indexOf(place.ride))).toList();
    return _Line(
      plan: plan,
      look: JourneyBarLook(
        // Up to the last ride skipped: a walk after it is walked still.
        strips: journeyKeys(
          before.take(before.lastIndexWhere((leg) => leg.isRide) + 1).toList(),
        ),
      ),
      caption: caption,
      cost: withCost ? arrivalCost(main.arrivalTime, plan.arrivalTime) : null,
      leavesAsMain: _sameMinute(plan.departureTime, main.departureTime),
      arrivesAsMain: _sameMinute(plan.arrivalTime, main.arrivalTime),
      onTap: _opener(plan),
    );
  }

  /// A plan that no longer works, on the day: faint, and why.
  _Line _lostLine(SavedTrip plan) {
    final why =
        'No longer works · '
        '${whyNoLongerWorks(main.itinerary, plan, now: now)}';
    return _Line(plan: plan, lost: true, caption: why, onTap: _opener(plan));
  }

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

  /// Plan A's row first, then [warning] about it, then the other rows
  /// under [label], then [lost] under [lostLabel]: every row on the same
  /// time axis.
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
            padding: EdgeInsets.only(left: grid.barsStart, top: 2),
            child: Text(
              hidden == 1 ? '1 more plan' : '$hidden more plans',
              style: AppText.footnote,
            ),
          ),
        ?footer,
      ],
    );
  }
}

/// To the minute shown: a plan leaving 30 s after Plan A leaves with it.
bool _sameMinute(DateTime a, DateTime b) => formatTime(a) == formatTime(b);

/// What a plan that no longer works is drawn at.
const double _kLostOpacity = 0.35;

const double _kLetter = 18;
const double _kLetterGap = 6;

/// One plan's row, and what it says.
class _Line {
  const _Line({
    required this.plan,
    this.look = const JourneyBarLook(),
    this.caption,
    this.purpose,
    this.cost,
    this.lost = false,
    this.leavesAsMain = false,
    this.arrivesAsMain = false,
    this.arrivalMissed = false,
    this.instead,
    this.onTap,
  });

  final SavedTrip plan;
  final JourneyBarLook look;

  /// Under the bars: where the plan can still be boarded, or what else
  /// they don't show.
  final String? caption;

  /// What the plan is for, and what it costs against Plan A: only read
  /// out, since the bars and times say both to the eye.
  final String? purpose;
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
    final rides = plan.itinerary.legs.where((leg) => leg.isRide);
    return [
      'Plan ${plan.letter}',
      ?(purpose ?? caption),
      'leaves ${formatTime(plan.departureTime)}',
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
    this._rows,
    this._changes,
    this._size,
    this.timeWidth, {
    required this.isStacked,
  });

  factory _Grid.of(BuildContext context, List<_Line> lines) {
    return _Grid._(
      [
        for (final line in lines)
          [
            for (final bar in journeyBarsOf(line.plan.itinerary))
              // A ride drawn without its name leaves its room to the others.
              line.look.strips.contains(bar.key) ||
                      line.look.gone.contains(bar.key)
                  ? bar.unnamed
                  : bar,
          ],
      ],
      {
        for (final line in lines)
          ...journeyKeys(
            line.plan.itinerary.legs,
          ).intersection(line.look.strips),
      },
      JourneyBarSize.of(context),
      JourneyTime.widthIn(context),
      isStacked: isTextLarge(context),
    );
  }

  final List<List<JourneyBar>> _rows;

  /// What some row draws as a strip: of these, the changes need room.
  final Set<String> _changes;
  final JourneyBarSize _size;
  final double timeWidth;

  /// The bars under the times rather than between them, for large text.
  final bool isStacked;

  (double, List<List<PlacedBar>>)? _laidOut;

  double get barHeight => _size.height;

  /// Where a row's bars start, and the lines under it.
  double get barsStart =>
      isStacked ? 0 : _kLetter + _kLetterGap + timeWidth + kJourneyTimeGap;

  /// Row [row]'s bars, in the [room] every row has for them.
  List<PlacedBar> barsIn(double room, int row) {
    if (_laidOut case (final laidOutFor, final rows) when laidOutFor == room) {
      return rows[row];
    }
    final rows = layOutPlans(_rows, room, _size.widthOf, changes: _changes);
    _laidOut = (room, rows);
    return rows[row];
  }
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
    final caption = line.caption;
    Widget times = _times();
    if (line.lost) times = Opacity(opacity: _kLostOpacity, child: times);
    final content = Padding(
      padding: EdgeInsets.symmetric(vertical: grid.isStacked ? 6 : 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          times,
          if (caption != null)
            Padding(
              padding: EdgeInsets.only(left: grid.barsStart, top: 3),
              child: Text(caption, style: AppText.caption),
            ),
        ],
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

  Widget _times() {
    final letter = PlanLetterTag.outlined(
      letter: line.plan.letter ?? '',
      size: _kLetter,
    );
    final departure = SizedBox(
      width: grid.timeWidth,
      child: JourneyTime(line.plan.departureTime, isFaint: line.leavesAsMain),
    );
    final arrival = JourneyTime(
      line.plan.arrivalTime,
      isFaint: line.arrivesAsMain,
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
    builder: (context, constraints) => JourneyBarRow.compared(
      bars: grid.barsIn(constraints.maxWidth, row),
      height: grid.barHeight,
      look: line.look,
    ),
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
              style: TextFormats.footnote.copyWith(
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
