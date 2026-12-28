import 'dart:async';

import 'package:flutter/widgets.dart';

import '../models/stop_time.dart';
import '../screens/connection_info_screen.dart';
import '../services/stop_times_service.dart';
import '../theme/app_colors.dart';
import '../utils/color_utils.dart';
import '../utils/departures_from.dart';
import '../navigation/routes.dart';
import '../utils/leg_helper.dart';
import '../utils/nearby_stops.dart';
import '../utils/reported_time.dart';
import 'bottom_overlay_card.dart';
import 'date_label.dart';
import 'delayed_time.dart';
import 'gtfs_fields_row.dart';
import 'pressable_highlight.dart';
import 'route_badge_pill.dart';
import 'skeletons/skeleton_shimmer.dart';
import '../theme/app_text.dart';
import '../utils/app_log.dart';
import '../theme/text_formats.dart';
import 'group_heading.dart';

/// Shows [StopDeparturesSheet] over the current screen.
///
/// Does nothing when [stopId] is missing, so callers can hand it a tapped
/// place without first checking whether that place is a real stop.
///
/// [referenceTime] is the journey's time at the stop, see [departuresFrom].
void showStopDeparturesSheet(
  BuildContext context, {
  required String? stopId,
  required String stopName,
  required DateTime referenceTime,
  required String? tz,
}) {
  if (stopId == null || stopId.isEmpty) return;

  context.open(
    StopDeparturesSheet(
      stopId: stopId,
      stopName: stopName,
      referenceTime: referenceTime,
      tz: tz,
    ),
  );
}

/// Bottom sheet shown when a stop in the itinerary (or on the map) is
/// tapped. Shows a live list of the stop's departures from the journey's time
/// there, or from now once that has passed. Tolerant of a missing [stopId]
/// and of empty/failed departures responses.
class StopDeparturesSheet extends StatefulWidget with Sheet<Never> {
  const StopDeparturesSheet({
    super.key,
    required this.stopId,
    required this.stopName,
    required this.referenceTime,
    required this.tz,
    this.clock = DateTime.now,
  });

  final String? stopId;
  final String stopName;

  /// The journey's time at the stop, see [departuresFrom].
  final DateTime referenceTime;

  /// The stop's time zone, null where it isn't known.
  final String? tz;

  /// Injected so tests can say what time it is.
  final DateTime Function() clock;

  @override
  String get routeLabel => 'Stop departures';

  @override
  State<StopDeparturesSheet> createState() => _StopDeparturesSheetState();
}

class _StopDeparturesSheetState extends State<StopDeparturesSheet> {
  /// When the sheet was opened, which its departures and heading are for.
  late final DateTime _now = widget.clock();
  late final DateTime? _from = departuresFrom(widget.referenceTime, now: _now);
  List<StopTime>? _departures;
  bool _isLoading = false;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadDepartures());
  }

  Future<void> _loadDepartures() async {
    final stopId = widget.stopId;
    if (stopId == null || stopId.isEmpty) return;

    setState(() {
      _isLoading = true;
      _hasError = false;
    });

    try {
      final response = await StopTimesService.fetchStopTimes(
        stopId: stopId,
        n: 8,
        startTime: _from,
      );
      if (!mounted) return;
      setState(() {
        _departures = response.stopTimes;
        _isLoading = false;
      });
    } catch (e, stackTrace) {
      AppLog.error(
        'StopDeparturesSheet',
        'Failed: load departures',
        error: e,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      setState(() {
        _departures = const [];
        _hasError = true;
        _isLoading = false;
      });
    }
  }

  void _openConnection(String tripId) {
    if (tripId.isEmpty) return;
    // Over the sheet, not instead of it: back from the trip comes back here.
    context.open(ConnectionInfoScreen(tripId: tripId));
  }

  @override
  Widget build(BuildContext context) {
    return BottomOverlayCard(
      title: widget.stopName,
      onDismiss: context.goBack,
      maxHeightFactor: 0.75,
      child: Flexible(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              GroupHeading(departuresFromText(_from, now: _now, tz: widget.tz)),
              const SizedBox(height: 8),
              _buildDeparturesList(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDeparturesList() {
    if (widget.stopId == null || widget.stopId!.isEmpty) {
      return const _EmptyNote('No live departures available for this stop.');
    }
    if (_isLoading) {
      return const _DeparturesLoadingSkeleton();
    }
    final departures = _departures;
    if (departures == null || departures.isEmpty) {
      return _EmptyNote(
        _hasError ? 'Could not load departures.' : 'No departures found.',
      );
    }
    return Column(
      children: [
        for (final (i, stopTime) in departures.indexed) ...[
          // The heading says the day it is from, and leaves out only today.
          if (dayStartedBy(departures, i, headedBy: _from ?? _now)
              case final day?)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 8, bottom: 4),
              child: DateLabel(day.at, tz: day.tz),
            ),
          _DepartureTile(
            stopTime: stopTime,
            onTap: () => _openConnection(stopTime.tripId),
          ),
        ],
      ],
    );
  }
}

class _EmptyNote extends StatelessWidget {
  const _EmptyNote(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Text(message, style: AppText.bodyMuted),
    );
  }
}

class _DeparturesLoadingSkeleton extends StatelessWidget {
  const _DeparturesLoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    return SkeletonShimmer(
      child: Column(
        children: List.generate(
          3,
          (_) => Container(
            margin: const EdgeInsets.only(bottom: 8),
            height: 56,
            decoration: BoxDecoration(
              color: const Color(0xFFE2E7EC),
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      ),
    );
  }
}

class _DepartureTile extends StatelessWidget {
  const _DepartureTile({required this.stopTime, required this.onTap});

  final StopTime stopTime;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final place = stopTime.place;
    final badgeColor = lineColorOrAccent(context, stopTime.routeColor);
    final badgeTextColor = onLineColorOrAccent(
      stopTime.routeColor,
      stopTime.routeTextColor,
    );
    final departure = ReportedTime.from(
      place.departure,
      place.scheduledDeparture,
      isLive: stopTime.realTime,
      tz: place.tz,
    );

    return PressableHighlight(
      onPressed: onTap,
      borderRadius: BorderRadius.circular(12),
      enableHaptics: false,
      // Level with the sheet's title.
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Icon(
              getLegIcon(stopTime.mode),
              size: 20,
              color: AppColors.black.withValues(alpha: 0.5),
            ),
            const SizedBox(width: 10),
            if (stopTime.displayName.isNotEmpty) ...[
              RouteBadgePill(
                label: stopTime.displayName,
                background: badgeColor,
                foreground: badgeTextColor,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                format: TextFormats.footnoteMedium,
                minWidth: RouteBadgePill.stackedMinWidth,
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    stopTime.headsign,
                    style: AppText.body,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  GtfsFieldsRow(
                    fields: {'trip': stopTime.tripId, 'stop': place.stopId},
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            DelayedTime.end(departure),
          ],
        ),
      ),
    );
  }
}
