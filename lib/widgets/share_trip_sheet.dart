import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:share_plus/share_plus.dart';

import '../environment.dart';
import '../models/itinerary.dart';
import '../navigation/routes.dart';
import '../services/calendar_service.dart';
import '../utils/itinerary_calendar_event.dart';
import '../utils/itinerary_text.dart';
import '../utils/time_utils.dart';
import '../utils/trip_link.dart';
import 'sheet_option.dart';
import 'validation_toast.dart';
import '../utils/app_log.dart';

/// Hands [text] to the system share sheet. A parameter so tests can see what
/// would have been shared.
typedef ShareText = Future<void> Function(String text, {String? subject});

Future<void> _shareWithSystem(String text, {String? subject}) =>
    SharePlus.instance.share(ShareParams(text: text, subject: subject));

/// Hands [event] to the rider's calendar app, and says whether one took it.
/// A parameter so tests can see what would have been added.
typedef AddToCalendar = Future<bool> Function(CalendarEvent event);

/// Asks how to share [itinerary], then shares it that way.
///
/// [addToCalendar] defaults to the system calendar where the platform has a
/// way in, and is left out of the sheet where it has none.
void showShareTripSheet(
  BuildContext context, {
  required Itinerary itinerary,
  String? fromName,
  String? toName,
  String? planLetter,
  String? linkId,
  ShareText share = _shareWithSystem,
  AddToCalendar? addToCalendar,
}) {
  context.openSheet<void>(
    label: ShareTripSheet.titleFor(planLetter),
    builder: (sheetContext) => ShareTripSheet(
      itinerary: itinerary,
      linkId: linkId,
      fromName: fromName,
      toName: toName,
      planLetter: planLetter,
      share: share,
      addToCalendar:
          addToCalendar ??
          (CalendarService.isSupported ? CalendarService.addEvent : null),
      onNoCalendarApp: () {
        if (!context.mounted) return;
        showValidationToast(context, 'No calendar app found');
      },
      onDismiss: () => Navigator.of(sheetContext).pop(),
    ),
  );
}

/// Three ways to share a trip, one at a time: they suit different people,
/// and a message holding all three is mostly a two-kilobyte link. Below them,
/// where the platform allows, the trip goes into the rider's own calendar.
class ShareTripSheet extends StatelessWidget {
  const ShareTripSheet({
    super.key,
    required this.itinerary,
    required this.onDismiss,
    required this.share,
    this.addToCalendar,
    this.onNoCalendarApp,
    this.fromName,
    this.toName,
    this.planLetter,
    this.linkId,
  });

  /// The sheet's heading, and the label of the button that opens it, so the
  /// rider sees the same words they tapped.
  static const String title = 'Share this trip';

  /// The sheet's title: a plan of a trip shares that plan alone, so it says
  /// which.
  static String titleFor(String? planLetter) =>
      planLetter == null ? title : 'Share Plan $planLetter';

  /// The letter of the plan shared, when it is one of a trip's plans.
  final String? planLetter;

  final Itinerary itinerary;

  /// The planner's id the links carry, where it is not [itinerary]'s own:
  /// for a journey with a stopover, the same rides joined at the stations.
  final String? linkId;

  final String? fromName;
  final String? toName;
  final VoidCallback onDismiss;
  final ShareText share;

  /// Null where there is no calendar to add to; the row is left out then.
  final AddToCalendar? addToCalendar;

  /// Called when no calendar app took the entry.
  final VoidCallback? onNoCalendarApp;

  /// The link for this trip, or null when the planner gave it no id — a trip
  /// saved before the app kept ids, or one rebuilt from its legs.
  TripLink? get _link {
    final id = linkId ?? itinerary.id;
    if (id == null || id.isEmpty) return null;
    return TripLink(itineraryId: id, host: Environment.transitousHost);
  }

  /// Which trip is shared, as a ride's sheet says which ride: when and
  /// where it leaves, when and where it gets in.
  String get _summary {
    final leaves = formatTime(itinerary.startTime);
    final arrives = formatTime(itinerary.endTime);
    final from = fromName == null ? '' : ' $fromName';
    final to = toName == null ? '' : ' $toName';
    return '$leaves$from – $arrives$to';
  }

  String get _subject {
    final text = itineraryAsText(itinerary, fromName: fromName, toName: toName);
    return text.substring(0, text.indexOf('\n'));
  }

  void _send(String how, String text) {
    AppLog.info('ShareTrip', 'Shared as $how');
    onDismiss();
    share(text, subject: _subject);
  }

  Future<void> _addToCalendar(AddToCalendar add) async {
    AppLog.info('ShareTrip', 'Shared to the calendar');
    onDismiss();
    final event = itineraryAsCalendarEvent(
      itinerary,
      fromName: fromName,
      toName: toName,
      link: _link?.shareLink,
    );
    if (await add(event)) return;
    AppLog.warning('ShareTrip', 'No calendar app took the event');
    onNoCalendarApp?.call();
  }

  @override
  Widget build(BuildContext context) {
    final link = _link;
    final addToCalendar = this.addToCalendar;
    const unavailable = 'Not available for this trip';
    return ActionSheetCard(
      title: ShareTripSheet.titleFor(planLetter),
      subtitle: _summary,
      onDismiss: onDismiss,
      options: [
        SheetOption(
          icon: LucideIcons.smartphone,
          title: 'App link',
          subtitle: link == null
              ? unavailable
              : 'Opens in Transportia+ or another MOTIS app',
          onTap: link == null
              ? null
              : () => _send('app link', link.shareLink.toString()),
        ),
        SheetOption(
          icon: LucideIcons.globe,
          title: 'Web link',
          subtitle: link == null
              ? unavailable
              : 'Opens in a browser, on ${link.host}',
          onTap: link == null
              ? null
              : () => _send('web link', link.webLink.toString()),
        ),
        SheetOption(
          icon: LucideIcons.listOrdered,
          title: 'Text',
          subtitle: 'The trip written out, step by step',
          onTap: () => _send(
            'text',
            itineraryAsText(itinerary, fromName: fromName, toName: toName),
          ),
        ),
        if (addToCalendar != null)
          SheetOption(
            icon: LucideIcons.calendarPlus,
            title: 'Add to calendar',
            subtitle: 'A filled-in event in your calendar app',
            onTap: () => _addToCalendar(addToCalendar),
          ),
      ],
    );
  }
}
