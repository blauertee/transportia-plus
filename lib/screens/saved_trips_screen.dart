import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../theme/ui_icons.dart';
import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../providers/theme_provider.dart';
import '../services/routing_options_service.dart';
import '../services/itinerary_refresh_service.dart';
import '../services/saved_trips_service.dart';
import '../utils/log_caught.dart';
import '../navigation/routes.dart';
import '../providers/trip_task.dart';
import '../widgets/app_screen.dart';
import '../widgets/buttons/text_action.dart';
import '../widgets/edit_saved_trip_overlay.dart';
import '../widgets/empty_state.dart';
import '../widgets/plan_actions_sheet.dart';
import '../widgets/saved_trip_card.dart';
import 'itinerary_list_screen.dart';
import 'itinerary_detail_screen.dart';
import '../theme/app_text.dart';
import '../widgets/group_heading.dart';

/// The full list of kept connections, split into what is still ahead and
/// what has already happened.
///
/// Past trips are hidden until asked for: the list is for what is ahead. They
/// stay a tap away, since the trip you took last week is the fastest route to
/// re-running the same journey.
class SavedTripsScreen extends StatefulWidget {
  const SavedTripsScreen({super.key, this.isOpen = true, this.now});

  /// Whether its tab is the one shown.
  final bool isOpen;

  /// The clock, for tests and drafts; the real one otherwise.
  final DateTime? now;

  @override
  State<SavedTripsScreen> createState() => _SavedTripsScreenState();
}

/// How often a near trip's plans are checked again while the list is open.
const Duration _kLiveEvery = Duration(minutes: 1);

/// From how long before Plan A leaves a trip's plans are kept live: what
/// the card says on the day is only as good as the last check.
const Duration _kLiveFrom = Duration(hours: 3);

class _SavedTripsScreenState extends State<SavedTripsScreen> {
  bool _isLoading = true;
  Timer? _liveTicker;
  bool _refreshing = false;

  /// A check has left out the trips of one plan, whose cards nobody saw.
  bool _isCheckDue = false;

  /// Whether the rider asked for the past trips. Not stored: every start of
  /// the app hides them again.
  bool _showsPast = false;

  DateTime get _now => widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _liveTicker = Timer.periodic(_kLiveEvery, (_) => unawaited(_refreshLive()));
  }

  @override
  void dispose() {
    _liveTicker?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(SavedTripsScreen old) {
    super.didUpdateWidget(old);
    if (widget.isOpen && _isCheckDue) unawaited(_refreshLive());
  }

  /// Whether the cards are on screen, and not another tab or a screen over
  /// them.
  bool get _isSeen =>
      widget.isOpen && (ModalRoute.isCurrentOf(context) ?? true);

  /// Checks every plan of the trips that are near or under way, and keeps
  /// what came back, as the detail screen does for the one it shows.
  ///
  /// A trip's other plans are checked behind that screen too, which says which
  /// of them carry on. A trip of one plan is only while its card is seen: most
  /// trips have one, and its own screen checks it.
  Future<void> _refreshLive() async {
    if (_refreshing || !mounted) return;
    _refreshing = true;
    try {
      final now = _now;
      final isSeen = _isSeen;
      _isCheckDue = !isSeen;
      final near = [
        for (final group in TripGroup.fromTrips(
          SavedTripsService.savedTripsListenable.value,
        ))
          if ((group.hasPlans || isSeen) &&
              !group.isPastAt(now) &&
              group.main.departureTime.isBefore(now.add(_kLiveFrom)))
            group,
      ];
      if (near.isEmpty) return;
      final options = await RoutingOptionsService.load();
      for (final plan in [for (final group in near) ...group.plans]) {
        if (!mounted) return;
        try {
          final result = await ItineraryRefreshService.refresh(
            plan.itinerary,
            options: options,
          );
          await SavedTripsService.storeLiveItinerary(
            id: plan.id,
            refreshed: result.itinerary,
            didRefresh: result.didRefresh,
            freshness: result.freshness,
            renumbered: result.renumbered,
            at: _now,
          );
        } catch (error, stack) {
          // One plan's check failing leaves its last stored times, and the
          // others still get theirs.
          logCaught(error, stack, name: 'SavedTripsScreen', context: 'live');
        }
      }
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _load() async {
    // Clear out anything long finished before showing the list, so the
    // pruning is invisible rather than something the user has to do.
    await SavedTripsService.pruneExpired();
    await SavedTripsService.getSavedTrips();
    if (mounted) {
      setState(() => _isLoading = false);
    }
    unawaited(_refreshLive());
  }

  void _openTrip(SavedTrip trip) {
    context.open(
      ItineraryDetailScreen(
        itinerary: trip.itinerary,
        savedTrip: trip,
        now: widget.now,
      ),
    );
  }

  void _openInMesh(TripGroup group) {
    unawaited(
      context.start(AddPlan.to(group.id), ItineraryListScreen.plansOf(group)),
    );
  }

  /// Puts [group]'s plans in the order of [plans], after [moved] was dragged.
  Future<void> _orderPlans(
    TripGroup group,
    List<SavedTrip> plans,
    SavedTrip moved,
  ) {
    // The letters stay in order down the card.
    final letter = group.plans[plans.indexOf(moved)].letter;
    return changeTripWithUndo(
      context,
      group,
      letter == moved.letter
          ? 'Plans reordered'
          : 'Plan ${moved.letter} is now Plan $letter',
      () => SavedTripsService.orderPlans(group.id, [
        for (final plan in plans) plan.id,
      ]),
    );
  }

  Future<void> _editTrip(TripGroup group) async {
    final trip = group.main;
    final edit = await context.open(
      group.hasPlans
          ? EditSavedTripOverlay.plans(group: group)
          : EditSavedTripOverlay(trip: trip),
    );
    if (edit == null || !mounted) return;
    if (edit.rename case final rename?) {
      unawaited(SavedTripsService.renameTrip(trip.id, rename.name));
    }
    switch (edit.action) {
      case null:
        return;
      case RemoveTrip() when !group.hasPlans:
        unawaited(SavedTripsService.removeTrip(trip.id));
      case RemoveTrip():
        unawaited(
          changeTripWithUndo(
            context,
            group,
            'Trip and its ${group.plans.length} plans removed',
            () => SavedTripsService.removeGroup(group.id),
          ),
        );
      case ViewTripInMesh():
        _openInMesh(group);
      case PlanAction(kind: PlanActionKind.open, :final plan):
        _openTrip(plan);
      case PlanAction(:final kind, :final plan):
        unawaited(changePlan(context, group, plan, kind));
    }
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();

    return AppScreen.tab(
      icon: UiIcons.savedTrips,
      title: 'Saved trips',
      subtitle: 'Rechecked for delays when you open them',
      scrollable: false,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      body: _isLoading
          ? const Center(child: CupertinoActivityIndicator(radius: 14))
          : ValueListenableBuilder<List<SavedTrip>>(
              valueListenable: SavedTripsService.savedTripsListenable,
              builder: (context, trips, _) {
                if (trips.isEmpty) return _emptyState();
                return _tripList(trips);
              },
            ),
    );
  }

  Widget _tripList(List<SavedTrip> trips) {
    final now = _now;
    final groups = TripGroup.fromTrips(trips);
    final upcoming = groups.where((g) => !g.isPastAt(now)).toList();
    // Most recently finished first — the useful end of the history.
    final past = groups.where((g) => g.isPastAt(now)).toList().reversed;

    return ListView(
      // Clears the floating navigation bar, as the timetables tab does.
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        if (upcoming.isEmpty)
          const _NothingAhead()
        else ...[
          _sectionLabel('Upcoming'),
          for (final group in upcoming) _card(group),
        ],
        if (past.isNotEmpty) _pastToggle(),
        if (past.isNotEmpty && _showsPast) ...[
          _sectionLabel('Past'),
          for (final group in past) _card(group),
        ],
        if (upcoming.isNotEmpty || _showsPast)
          _cardHint(canDragPlans: upcoming.any((group) => group.hasPlans)),
      ],
    );
  }

  /// Under what is ahead, where it stays when tapped: the past trips open
  /// below it.
  Widget _pastToggle() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Center(
      child: TextAction(
        label: _showsPast ? 'Hide past trips' : 'Show past trips',
        chevron: _showsPast ? UiIcons.collapse : UiIcons.expand,
        onTap: () => setState(() => _showsPast = !_showsPast),
      ),
    ),
  );

  /// What the cards above can do.
  Widget _cardHint({required bool canDragPlans}) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
    child: Text.rich(
      TextSpan(
        children: [
          const TextSpan(text: 'Tap a trip to open it. Tap '),
          // The card's own button, drawn as it is there.
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Icon(
              UiIcons.more,
              size: 16,
              color: AppText.subtitle.color,
              semanticLabel: 'the more button',
            ),
          ),
          const TextSpan(
            text: ' or long press to rename, remove or manage its plans.',
          ),
          if (canDragPlans)
            const TextSpan(
              text:
                  ' Hold a plan and drag it to change the order, or '
                  'to the bin to remove it.',
            ),
        ],
      ),
      textAlign: TextAlign.center,
      style: AppText.subtitle,
    ),
  );

  Widget _card(TripGroup group) {
    final hasPlans = group.hasPlans;
    return SavedTripCard(
      // The card keeps what is dragged on it, and moves when Plan A leaves
      // at another time.
      key: ValueKey(group.id),
      group: group.asItRuns,
      onTap: () => _openTrip(group.main),
      // As it is stored: its own screen works out how it runs.
      onOpenPlan: (plan) => _openTrip(group.counterpartOf(plan)!),
      onOpenMesh: hasPlans ? () => _openInMesh(group) : null,
      onOrderPlans: hasPlans
          ? (plans, moved) => _orderPlans(group, plans, moved)
          : null,
      onRemovePlan: hasPlans
          ? (plan) => changePlan(context, group, plan, PlanActionKind.remove)
          : null,
      onLongPress: () => unawaited(_editTrip(group)),
      recovery: ItineraryListScreen.recoveryFor(context, group, () => _now),
      now: widget.now,
    );
  }

  Widget _sectionLabel(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: GroupHeading(text),
    );
  }

  Widget _emptyState() {
    return const Center(
      child: EmptyState(
        padding: EdgeInsets.symmetric(horizontal: 32),
        icon: ScreenIcon(),
        title: 'No saved trips yet',
        subtitle:
            'Search for a journey, then tap the bookmark on the connection '
            'you want to keep.',
      ),
    );
  }
}

/// In place of the upcoming trips when all that is saved is past.
class _NothingAhead extends StatelessWidget {
  const _NothingAhead();

  @override
  Widget build(BuildContext context) => const EmptyState(
    padding: EdgeInsets.fromLTRB(32, 48, 32, 8),
    title: 'No upcoming trips',
    subtitle:
        'Search for a journey, then tap the bookmark on the connection '
        'you want to keep.',
  );
}
