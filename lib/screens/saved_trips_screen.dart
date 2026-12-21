import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../providers/theme_provider.dart';
import '../services/routing_options_service.dart';
import '../services/itinerary_refresh_service.dart';
import '../services/saved_trips_service.dart';
import '../utils/app_log.dart';
import '../utils/log_caught.dart';
import '../theme/app_colors.dart';
import '../navigation/routes.dart';
import '../providers/trip_task.dart';
import '../widgets/app_screen.dart';
import '../widgets/edit_saved_trip_overlay.dart';
import '../widgets/empty_state.dart';
import '../widgets/saved_trip_card.dart';
import '../widgets/validation_toast.dart';
import 'itinerary_list_screen.dart';
import 'itinerary_detail_screen.dart';
import '../theme/app_text.dart';

/// The full list of kept connections, split into what is still ahead and
/// what has already happened.
///
/// Past trips are not hidden outright: seeing the trip you took last week
/// is how you find it again, and it is the fastest route to re-running the
/// same journey.
class SavedTripsScreen extends StatefulWidget {
  const SavedTripsScreen({super.key, this.now});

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

  /// Checks every plan of the trips that are near or under way, and keeps
  /// what came back, as the detail screen does for the one it shows.
  Future<void> _refreshLive() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      final now = _now;
      final near = [
        for (final group in TripGroup.fromTrips(
          SavedTripsService.savedTripsListenable.value,
        ))
          if (group.hasPlans &&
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
        _withUndo(
          group,
          'Trip and its ${group.plans.length} plans removed',
          () => SavedTripsService.removeGroup(group.id),
        );
      case ViewTripInMesh():
        unawaited(
          context.start(
            AddPlan.to(group.id),
            ItineraryListScreen.plansOf(group),
          ),
        );
      case PlanAction(:final kind, :final plan):
        _doToPlan(group, plan, kind);
    }
  }

  void _doToPlan(TripGroup group, SavedTrip plan, PlanActionKind kind) {
    switch (kind) {
      case PlanActionKind.open:
        _openTrip(plan);
      case PlanActionKind.makeMain:
        _withUndo(
          group,
          'Plan ${plan.letter} is now Plan A',
          () => SavedTripsService.makeMain(plan.id),
        );
      case PlanActionKind.keepOnly:
        _withUndo(
          group,
          'Kept Plan ${plan.letter} only',
          () => SavedTripsService.keepOnly(plan.id),
        );
      case PlanActionKind.remove:
        _withUndo(
          group,
          'Plan ${plan.letter} removed',
          () => SavedTripsService.removeTrip(plan.id),
        );
    }
  }

  /// Runs an edit to [group]'s plans and offers to undo it: the trip comes
  /// back exactly as it was.
  void _withUndo(
    TripGroup group,
    String message,
    Future<void> Function() edit,
  ) {
    final before = List.of(group.plans);
    unawaited(
      edit().then((_) {
        if (!mounted) return;
        showConfirmationToast(
          context,
          message,
          actionLabel: 'Undo',
          onAction: () {
            AppLog.info('SavedTripsScreen', 'Undo: $message');
            unawaited(SavedTripsService.restoreGroup(group.id, before));
          },
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();

    return AppScreen.tab(
      icon: LucideIcons.bookmark,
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
        if (upcoming.isNotEmpty) ...[
          _sectionLabel('Upcoming'),
          for (final group in upcoming) _card(group),
        ],
        if (past.isNotEmpty) ...[
          _sectionLabel('Past'),
          for (final group in past) _card(group),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'Tap a trip to open it. Tap '),
                // The card's own button, drawn as it is there.
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Icon(
                    LucideIcons.ellipsis,
                    size: 16,
                    color: AppText.subtitle.color,
                    semanticLabel: 'the more button',
                  ),
                ),
                const TextSpan(
                  text: ' or long press to rename, remove or manage its plans.',
                ),
              ],
            ),
            textAlign: TextAlign.center,
            style: AppText.subtitle,
          ),
        ),
      ],
    );
  }

  Widget _card(TripGroup group) {
    if (!group.hasPlans) {
      return SavedTripCard(
        trip: group.main,
        onTap: () => _openTrip(group.main),
        onLongPress: () => unawaited(_editTrip(group)),
        now: widget.now,
      );
    }
    return SavedTripCard.plans(
      group: group,
      onTap: () => _openTrip(group.main),
      onOpenPlan: _openTrip,
      onLongPress: () => unawaited(_editTrip(group)),
      recovery: ItineraryListScreen.recoveryFor(context, group, _now),
      now: widget.now,
    );
  }

  Widget _sectionLabel(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: AppColors.black.withValues(alpha: 0.5),
        ),
      ),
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
