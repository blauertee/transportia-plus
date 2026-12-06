import 'package:flutter/cupertino.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/saved_trip.dart';
import '../utils/time_utils.dart';
import 'overlay_dialog.dart';

/// Rename or remove a saved trip.
///
/// Leaving the field empty restores the generated label — a route and a
/// timestamp — rather than forcing a name.
class EditSavedTripOverlay extends StatefulWidget {
  const EditSavedTripOverlay({
    super.key,
    required this.trip,
    required this.onRename,
    required this.onDelete,
  });

  final SavedTrip trip;

  /// Called with the new name, or null to fall back to the generated label.
  final ValueChanged<String?> onRename;

  final VoidCallback onDelete;

  @override
  State<EditSavedTripOverlay> createState() => _EditSavedTripOverlayState();
}

class _EditSavedTripOverlayState extends State<EditSavedTripOverlay> {
  late final TextEditingController _nameController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.trip.label ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _save() {
    final name = _nameController.text.trim();
    widget.onRename(name.isEmpty ? null : name);
    Navigator.of(context).pop();
  }

  void _delete() {
    widget.onDelete();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final trip = widget.trip;
    final departure = trip.departureTime.toLocal();

    return OverlayDialogCard(
      header: OverlayDialogHeader(
        icon: LucideIcons.bookmark,
        title: 'Edit saved trip',
        subtitle: '${trip.fromName} → ${trip.toName}',
      ),
      body: [
        OverlayField(
          label: 'Name',
          hint: 'Leave empty to use the departure time.',
          child: OverlayTextField(
            controller: _nameController,
            placeholder:
                '${formatRelativeDay(departure)} ${formatTime(departure)}',
            onSubmitted: (_) => _save(),
          ),
        ),
      ],
      actions: OverlayDialogActions(
        onCancel: () => Navigator.of(context).pop(),
        onConfirm: _save,
      ),
      destructive: OverlayDestructiveAction(
        label: 'Remove trip',
        onTap: _delete,
      ),
    );
  }
}
