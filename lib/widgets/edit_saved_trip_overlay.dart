import 'package:flutter/cupertino.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../theme/app_colors.dart';
import '../utils/time_utils.dart';
import '../utils/trip_plan_summary.dart';
import 'overlay_dialog.dart';
import 'plan_letter_tag.dart';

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
       planActions = null;

  /// The sheet of a trip with plans: every plan with its role and actions.
  EditSavedTripOverlay.plans({
    super.key,
    required TripGroup this.group,
    required PlanActions this.planActions,
    required this.onRename,
    required this.onDelete,
  }) : trip = group.main;

  final SavedTrip trip;
  final TripGroup? group;
  final PlanActions? planActions;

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

  /// Runs a plan action and closes the sheet: the card shows the result,
  /// and the toast offers Undo.
  void _act(ValueChanged<SavedTrip> action, SavedTrip plan) {
    Navigator.of(context).pop();
    action(plan);
  }

  @override
  Widget build(BuildContext context) {
    final trip = widget.trip;

    return OverlayDialogCard(
      children: [
        OverlayDialogHeader(
          icon: widget.group == null
              ? LucideIcons.bookmark
              : LucideIcons.layers,
          title: widget.group == null ? 'Saved trip' : trip.toName,
          subtitle: widget.group == null
              ? '${trip.fromName} → ${trip.toName}'
              : 'from ${trip.fromName} · '
                    '${widget.group!.plans.length} plans',
        ),
        if (widget.group case final group?) ...[
          const SizedBox(height: 16),
          // In the order the card and the switcher list them.
          for (final plan in [
            group.main,
            for (final other in otherPlans(group)) other.plan,
          ])
            _PlanEntry(
              plan: plan,
              role: plan.isMainPlan
                  ? null
                  : summarizePlan(group.main, plan).role,
              onAction: (action) => _act(action, plan),
              actions: widget.planActions!,
            ),
        ],
        const SizedBox(height: 20),
        const OverlayFieldLabel('Name'),
        const SizedBox(height: 8),
        OverlayTextField(
          controller: _nameController,
          placeholder: trip.toName,
          onSubmitted: (_) => _save(),
        ),
        const SizedBox(height: 8),
        Text(
          'Leave empty to use the destination.',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: AppColors.black.withValues(alpha: 0.4),
          ),
        ),
        const SizedBox(height: 24),
        // The plan actions above take effect at once; this saves the name
        // alone, and says so.
        OverlayDialogActions(
          onCancel: () => Navigator.of(context).pop(),
          onConfirm: _save,
          confirmLabel: 'Save name',
        ),
        const SizedBox(height: 12),
        _RemoveTripButton(
          onTap: _delete,
          label: widget.group == null
              ? 'Remove trip'
              : 'Remove trip and all plans',
        ),
      ],
    );
  }
}

/// One plan in the trip sheet: tag, times, role, and a ⋯ that unfolds its
/// actions under it.
class _PlanEntry extends StatefulWidget {
  const _PlanEntry({
    required this.plan,
    required this.role,
    required this.actions,
    required this.onAction,
  });

  final SavedTrip plan;

  /// What the plan is for; null for Plan A.
  final String? role;
  final PlanActions actions;
  final ValueChanged<ValueChanged<SavedTrip>> onAction;

  @override
  State<_PlanEntry> createState() => _PlanEntryState();
}

class _PlanEntryState extends State<_PlanEntry> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final accent = AppColors.accentOf(context);
    final times =
        '${formatTime(plan.departureTime)} – ${formatTime(plan.arrivalTime)}';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: AppColors.black.withValues(alpha: 0.035),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              child: Row(
                children: [
                  PlanLetterTag(letter: plan.letter ?? '', size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          times,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.black,
                          ),
                        ),
                        if (widget.role case final role?)
                          Text(
                            role,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: AppColors.black.withValues(alpha: 0.55),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Semantics(
                    button: true,
                    label: 'Actions for Plan ${plan.letter}',
                    excludeSemantics: true,
                    child: Icon(
                      LucideIcons.ellipsis,
                      size: 20,
                      color: AppColors.black.withValues(alpha: 0.5),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_open)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _ActionChip(
                    label: 'Open',
                    color: accent,
                    onTap: () => widget.onAction(widget.actions.onOpen),
                  ),
                  if (!plan.isMainPlan)
                    _ActionChip(
                      label: 'Make it Plan A',
                      color: accent,
                      onTap: () => widget.onAction(widget.actions.onMakeMain),
                    ),
                  _ActionChip(
                    label: 'Keep only this plan',
                    color: accent,
                    onTap: () => widget.onAction(widget.actions.onKeepOnly),
                  ),
                  _ActionChip(
                    label: 'Remove',
                    color: AppColors.disrupted,
                    onTap: () => widget.onAction(widget.actions.onRemove),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ActionChip extends StatelessWidget {
  const _ActionChip({
    required this.label,
    required this.color,
    required this.onTap,
  });

  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ),
    );
  }
}

class _RemoveTripButton extends StatelessWidget {
  const _RemoveTripButton({required this.onTap, required this.label});

  final VoidCallback onTap;
  final String label;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.disrupted.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              LucideIcons.trash2,
              size: 18,
              color: AppColors.disrupted,
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.disrupted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
