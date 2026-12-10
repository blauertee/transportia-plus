import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../theme/app_colors.dart';
import '../utils/time_utils.dart';
import '../utils/trip_plan_summary.dart';
import 'overlay_dialog.dart';
import 'plan_letter_tag.dart';
import 'sheet_option.dart';

/// What the trip sheet can do to one plan of a trip.
class PlanActions {
  const PlanActions({
    required this.onMakeMain,
    required this.onKeepOnly,
    required this.onRemove,
    required this.onOpen,
  });

  final ValueChanged<SavedTrip> onMakeMain;
  final ValueChanged<SavedTrip> onKeepOnly;
  final ValueChanged<SavedTrip> onRemove;
  final ValueChanged<SavedTrip> onOpen;
}

/// Rename or remove a saved trip, and, for a trip with plans, manage each
/// plan: make it Plan A, keep only it, or remove it.
///
/// Leaving the field empty restores the generated label — a route and a
/// timestamp — rather than forcing a name.
class EditSavedTripOverlay extends StatefulWidget {
  const EditSavedTripOverlay({
    super.key,
    required this.trip,
    required this.onRename,
    required this.onDelete,
  }) : group = null,
       planActions = null,
       onViewMesh = null;

  /// The sheet of a trip with plans: every plan with its role and actions.
  EditSavedTripOverlay.plans({
    super.key,
    required TripGroup this.group,
    required PlanActions this.planActions,
    required this.onRename,
    required this.onDelete,
    this.onViewMesh,
  }) : trip = group.main;

  final SavedTrip trip;
  final TripGroup? group;
  final PlanActions? planActions;

  /// Called with the new name, or null to fall back to the generated label.
  final ValueChanged<String?> onRename;

  final VoidCallback onDelete;

  /// Opens the trip's plans side by side in the Mesh, once the sheet is
  /// closed.
  final VoidCallback? onViewMesh;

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

  /// Runs a plan action and closes the dialog: the card shows the result,
  /// and the toast offers Undo. A name typed first is kept, not lost.
  void _act(ValueChanged<SavedTrip> action, SavedTrip plan) {
    _close();
    action(plan);
  }

  /// Closes the dialog, keeping a name typed first.
  void _close() {
    final name = _nameController.text.trim();
    if (name != (widget.trip.label ?? '')) {
      widget.onRename(name.isEmpty ? null : name);
    }
    Navigator.of(context).pop();
  }

  /// [plan]'s row: tag, times and role. A tap opens its actions, as a
  /// sheet of their own.
  OverlayRow _planRow(BuildContext context, TripGroup group, SavedTrip plan) {
    final role = plan.isMainPlan ? null : summarizePlan(group.main, plan).role;
    final tag = PlanLetterTag(letter: plan.letter ?? '', size: 22);
    return OverlayRow.item(
      leading: tag,
      title: _times(plan),
      subtitle: role,
      semanticLabel:
          'Plan ${plan.letter}, ${_times(plan)}${role == null ? '' : ', $role'}',
      onTap: () => _openPlanActions(plan, role, tag),
    );
  }

  void _openPlanActions(SavedTrip plan, String? role, Widget tag) {
    final actions = widget.planActions!;
    final times = _times(plan);
    unawaited(
      showActionSheet(
        context,
        title: 'Plan ${plan.letter}',
        label: 'Plan actions',
        subtitle: role == null ? times : '$times · $role',
        leading: tag,
        options: (close) {
          SheetOption option(
            IconData icon,
            String title,
            ValueChanged<SavedTrip> action,
          ) => SheetOption(
            icon: icon,
            title: title,
            onTap: () {
              close();
              _act(action, plan);
            },
          );
          return [
            option(LucideIcons.arrowRight, 'Open', actions.onOpen),
            if (!plan.isMainPlan)
              option(
                LucideIcons.arrowUpToLine,
                'Make it Plan A',
                actions.onMakeMain,
              ),
            option(
              LucideIcons.circleCheck,
              'Keep only this plan',
              actions.onKeepOnly,
            ),
            option(LucideIcons.trash2, 'Remove', actions.onRemove),
          ];
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final trip = widget.trip;
    final group = widget.group;

    return OverlayDialogCard(
      header: OverlayDialogHeader(
        icon: group == null ? LucideIcons.bookmark : LucideIcons.layers,
        title: 'Edit saved trip',
        subtitle: '${trip.fromName} → ${trip.toName}',
      ),
      body: [
        if (group != null)
          OverlayRowGroup(
            rows: [
              // In the order the card lists them: backups for Plan A's
              // changes first.
              for (final plan in plansInOrder(group))
                _planRow(context, group, plan),
            ],
          ),
        // Apart from the plans, so it doesn't read as one more.
        if (group != null)
          if (widget.onViewMesh case final view?)
            OverlayRowGroup(
              rows: [
                OverlayRow.answer(
                  leading: Icon(
                    LucideIcons.route,
                    size: 20,
                    color: AppColors.accentOf(context),
                  ),
                  title: 'View in Mesh',
                  subtitle: 'Every plan side by side',
                  onTap: () {
                    _close();
                    view();
                  },
                ),
              ],
            ),
        OverlayField(
          label: 'Name',
          hint: 'Leave empty to use the destination.',
          child: OverlayTextField(
            controller: _nameController,
            placeholder: trip.toName,
            onSubmitted: (_) => _save(),
          ),
        ),
      ],
      actions: OverlayDialogActions(
        onCancel: () => Navigator.of(context).pop(),
        onConfirm: _save,
      ),
      destructive: OverlayDestructiveAction(
        label: group == null ? 'Remove trip' : 'Remove trip and all plans',
        onTap: _delete,
      ),
    );
  }
}

String _times(SavedTrip plan) =>
    '${formatTime(plan.departureTime)} – ${formatTime(plan.arrivalTime)}';
