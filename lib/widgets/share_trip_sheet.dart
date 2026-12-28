import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

import '../theme/ui_icons.dart';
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
import '../utils/log_caught.dart';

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
/// The sheet opens at once: a [linkId] still being asked of the planner
/// fills in the link rows when it comes, so the rider never taps the
/// button twice waiting for it.
///
/// [addToCalendar] defaults to the system calendar where the platform has a
/// way in, and is left out of the sheet where it has none.
void showShareTripSheet(
  BuildContext context, {
  required Itinerary itinerary,
  String? fromName,
  String? toName,
  String? planLetter,
  Future<String?>? linkId,
  ShareText share = _shareWithSystem,
  AddToCalendar? addToCalendar,
}) {
  context.open(
    ShareTripSheet(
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
    ),
  );
}

/// Three ways to share a trip, one at a time: they suit different people,
/// and a message holding all three is mostly a two-kilobyte link. Below them,
/// where the platform allows, the trip goes into the rider's own calendar.
class ShareTripSheet extends StatefulWidget with Sheet<Never> {
  const ShareTripSheet({
    super.key,
    required this.itinerary,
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
  /// Still being asked for while the sheet is open; null when it comes
  /// back with none.
  final Future<String?>? linkId;

  final String? fromName;
  final String? toName;
  final ShareText share;

  /// Null where there is no calendar to add to; the row is left out then.
  final AddToCalendar? addToCalendar;

  /// Called when no calendar app took the entry.
  final VoidCallback? onNoCalendarApp;

  @override
  String get routeLabel => titleFor(planLetter);

  @override
  State<ShareTripSheet> createState() => _ShareTripSheetState();
}

class _ShareTripSheetState extends State<ShareTripSheet> {
  /// Whether [ShareTripSheet.linkId] is still on its way.
  late bool _waitingForLink = widget.linkId != null;
  String? _linkId;

  @override
  void initState() {
    super.initState();
    widget.linkId
        ?.catchError((Object e, StackTrace stackTrace) {
          logCaught(e, stackTrace, name: 'ShareTrip', context: 'link id');
          return null;
        })
        .then((id) {
          if (!mounted) return;
          setState(() {
            _linkId = id;
            _waitingForLink = false;
          });
        });
  }

  Itinerary get _itinerary => widget.itinerary;

  /// The link for this trip, or null when the planner gave it no id — a trip
  /// saved before the app kept ids, or one rebuilt from its legs.
  TripLink? get _link {
    final id = _linkId ?? _itinerary.id;
    if (id == null || id.isEmpty) return null;
    return TripLink(itineraryId: id, host: Environment.transitousHost);
  }

  /// Which trip is shared, as a ride's sheet says which ride: when and
  /// where it leaves, when and where it gets in; and on which day.
  String get _summary {
    final (startTz, endTz) = (_itinerary.startTz, _itinerary.endTz);
    final leaves = formatTime(_itinerary.startTime, tz: startTz);
    final arrives = formatTime(_itinerary.endTime, tz: endTz);
    final fromName = widget.fromName;
    final toName = widget.toName;
    final from = fromName == null ? '' : ' $fromName';
    final to = toName == null ? '' : ' $toName';
    final day = formatDateRange(
      _itinerary.startTime,
      _itinerary.endTime,
      startTz: startTz,
      endTz: endTz,
    );
    return '$day · $leaves$from – $arrives$to';
  }

  String get _text => itineraryAsText(
    _itinerary,
    fromName: widget.fromName,
    toName: widget.toName,
  );

  String get _subject {
    final text = _text;
    return text.substring(0, text.indexOf('\n'));
  }

  void _send(String how, String text) {
    AppLog.info('ShareTrip', 'Shared as $how');
    context.goBack();
    widget.share(text, subject: _subject);
  }

  Future<void> _addToCalendar(AddToCalendar add) async {
    AppLog.info('ShareTrip', 'Shared to the calendar');
    final event = itineraryAsCalendarEvent(
      _itinerary,
      fromName: widget.fromName,
      toName: widget.toName,
      link: _link?.shareLink,
    );
    final onNoCalendarApp = widget.onNoCalendarApp;
    context.goBack();
    if (await add(event)) return;
    AppLog.warning('ShareTrip', 'No calendar app took the event');
    onNoCalendarApp?.call();
  }

  @override
  Widget build(BuildContext context) {
    final addToCalendar = widget.addToCalendar;
    return ActionSheetCard(
      title: ShareTripSheet.titleFor(widget.planLetter),
      subtitle: _summary,
      options: [
        ..._linkOptions(),
        SheetOption(
          icon: UiIcons.shareAsText,
          title: 'Text',
          subtitle: 'The trip written out, step by step',
          onTap: () => _send('text', _text),
        ),
        if (addToCalendar != null)
          // Waits with the links: the event carries one.
          _waitingForLink
              ? const SheetOption.loading(
                  icon: UiIcons.addToCalendar,
                  title: 'Add to calendar',
                )
              : SheetOption(
                  icon: UiIcons.addToCalendar,
                  title: 'Add to calendar',
                  subtitle: 'A filled-in event in your calendar app',
                  onTap: () => _addToCalendar(addToCalendar),
                ),
      ],
    );
  }

  List<SheetOption> _linkOptions() {
    if (_waitingForLink) {
      return const [
        SheetOption.loading(icon: UiIcons.thisPhone, title: 'App link'),
        SheetOption.loading(icon: UiIcons.website, title: 'Web link'),
      ];
    }
    final link = _link;
    const unavailable = 'Not available for this trip';
    return [
      SheetOption(
        icon: UiIcons.thisPhone,
        title: 'App link',
        subtitle: link == null
            ? unavailable
            : 'Opens in Transportia+ or another MOTIS app',
        onTap: link == null
            ? null
            : () => _send('app link', link.shareLink.toString()),
      ),
      SheetOption(
        icon: UiIcons.website,
        title: 'Web link',
        subtitle: link == null
            ? unavailable
            : 'Opens in a browser, on ${link.host}',
        onTap: link == null
            ? null
            : () => _send('web link', link.webLink.toString()),
      ),
    ];
  }
}
