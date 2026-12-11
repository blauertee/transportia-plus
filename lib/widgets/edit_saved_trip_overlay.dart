import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../navigation/routes.dart';
import '../theme/app_colors.dart';
import '../utils/time_utils.dart';
import '../utils/trip_plan_summary.dart';
import 'overlay_dialog.dart';
import 'plan_letter_tag.dart';
import 'sheet_option.dart';

/// What the rider did in [EditSavedTripOverlay].
class SavedTripEdit {
  const SavedTripEdit({this.rename, this.action});

  /// The name typed, when it is another than before. A name typed before
  /// [action] was picked is kept, not lost.
  final TripRename? rename;

  /// What to do to the trip, when something was picked.
  final TripAction? action;
}

/// A new name for the trip; null falls back to the generated label.
class TripRename {
  const TripRename(this.name);

  final String? name;
}

/// What can be done to a trip, or to one plan of it.
sealed class TripAction {
  const TripAction();
}

class RemoveTrip extends TripAction {
  const RemoveTrip();
}

/// Every plan side by side in the Mesh.
class ViewTripInMesh extends TripAction {
  const ViewTripInMesh();
}

/// Something done to [plan] alone.
class PlanAction extends TripAction {
  const PlanAction(this.kind, this.plan);

  final PlanActionKind kind;
  final SavedTrip plan;
}

enum PlanActionKind { open, makeMain, keepOnly, remove }

/// Rename or remove a saved trip, and, for a trip with plans, manage each
/// plan: make it Plan A, keep only it, or remove it.
///
/// Leaving the field empty restores the generated label — a route and a
/// timestamp — rather than forcing a name.
///
/// It changes nothing itself: the answer says what to do.
class EditSavedTripOverlay extends StatefulWidget with Dialog<SavedTripEdit> {
  const EditSavedTripOverlay({super.key, required this.trip}) : group = null;

  /// The sheet of a trip with plans: every plan with its role and actions.
  EditSavedTripOverlay.plans({super.key, required TripGroup this.group})
    : trip = group.main;

  final SavedTrip trip;
  final TripGroup? group;

  @override
  String get routeLabel => 'Edit saved trip';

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

  /// The name as typed, or null where it is the one the trip has.
  TripRename? get _rename {
    final name = _nameController.text.trim();
    if (name == (widget.trip.label ?? '')) return null;
    return TripRename(name.isEmpty ? null : name);
  }

  void _save() => widget.answer(context, SavedTripEdit(rename: _rename));

  void _delete() =>
      widget.answer(context, const SavedTripEdit(action: RemoveTrip()));

  /// Closes the dialog with [action] to run: the card shows the result, and
  /// the toast offers Undo. A name typed first goes along.
  void _act(TripAction action) =>
      widget.answer(context, SavedTripEdit(rename: _rename, action: action));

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
    final times = _times(plan);
    SheetOption option(IconData icon, String title, PlanActionKind kind) =>
        SheetOption(
          icon: icon,
          title: title,
          onTap: () => _act(PlanAction(kind, plan)),
        );
    unawaited(
      showActionSheet(
        context,
        ActionSheet(
          title: 'Plan ${plan.letter}',
          label: 'Plan actions',
          subtitle: role == null ? times : '$times · $role',
          leading: tag,
          options: [
            option(LucideIcons.arrowRight, 'Open', PlanActionKind.open),
            if (!plan.isMainPlan)
              option(
                LucideIcons.arrowUpToLine,
                'Make it Plan A',
                PlanActionKind.makeMain,
              ),
            option(
              LucideIcons.circleCheck,
              'Keep only this plan',
              PlanActionKind.keepOnly,
            ),
            option(LucideIcons.trash2, 'Remove', PlanActionKind.remove),
          ],
        ),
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
                onTap: () => _act(const ViewTripInMesh()),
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
      actions: OverlayDialogActions(onCancel: context.goBack, onConfirm: _save),
      destructive: OverlayDestructiveAction(
        label: group == null ? 'Remove trip' : 'Remove trip and all plans',
        onTap: _delete,
      ),
    );
  }
}

String _times(SavedTrip plan) =>
    '${formatTime(plan.departureTime)} – ${formatTime(plan.arrivalTime)}';
