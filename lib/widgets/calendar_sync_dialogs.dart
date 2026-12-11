import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/device_calendar.dart';
import '../navigation/routes.dart';
import 'overlay_dialog.dart';

/// "no trips", "1 trip", "3 trips".
String _trips(int count) => switch (count) {
  0 => 'no trips',
  1 => '1 trip',
  _ => '$count trips',
};

/// Asked when the setting goes off: whether to remove the events the app
/// wrote, keeping them unless the rider says otherwise.
///
/// The app's own calendar holds nothing but trips, so it goes as a whole;
/// in any other calendar each event is checked before it is removed.
///
/// Answers true to remove them.
class RemoveTripsDialog extends StatelessWidget with Dialog<bool> {
  RemoveTripsDialog({
    super.key,
    required int count,
    required DeviceCalendar calendar,
  }) : title = calendar.isOwn ? 'Remove the calendar?' : 'Remove added trips?',
       subtitle = calendar.name,
       body = calendar.isOwn
           ? 'It holds ${_trips(count)}. Remove it from your phone, or keep '
                 'it with the trips in it.'
           : '${_trips(count)} ${count == 1 ? 'was' : 'were'} added to '
                 '${calendar.name}. Events you changed yourself stay either '
                 'way.';

  final String title;
  final String subtitle;
  final String body;

  @override
  String get routeLabel => 'Remove trips from the calendar';

  @override
  Widget build(BuildContext context) {
    return OverlayDialogCard(
      header: OverlayDialogHeader(
        icon: LucideIcons.calendarX,
        title: title,
        subtitle: subtitle,
      ),
      body: [OverlayDialogText(body)],
      actions: OverlayDialogActions.destructive(
        cancelLabel: 'Keep',
        confirmLabel: 'Remove',
        onCancel: () => answer(context, false),
        onConfirm: () => answer(context, true),
      ),
    );
  }
}
