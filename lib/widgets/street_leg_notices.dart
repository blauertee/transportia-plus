import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/itinerary.dart';
import '../theme/app_colors.dart';
import '../utils/leg_helper.dart';
import '../utils/street_leg_limits.dart';
import 'warning_notice.dart';

/// The mode's own icon when every stretch shares one, the warning triangle
/// for a mix.
IconData _iconFor(Iterable<StreetOverrun> overruns) {
  final modes = {for (final o in overruns) o.mode};
  return modes.length == 1
      ? getLegIcon(modes.single)
      : LucideIcons.triangleAlert;
}

/// Over routes that only the wider search found, because the rider's limits
/// found none: says which ends ran over and by how much. Nothing to do about
/// it, so no action.
///
/// With [onDismiss] it floats, for laying over the graph.
class OverLimitNotice extends StatelessWidget {
  const OverLimitNotice({
    super.key,
    required this.overruns,
    required this.routeCount,
    this.onDismiss,
  });

  /// The longest at each end, as [longestOverruns] gives them. Never empty.
  final List<StreetOverrun> overruns;
  final int routeCount;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final text = overLimitNoticeText(overruns, routeCount: routeCount);
    final icon = _iconFor(overruns);
    final onDismiss = this.onDismiss;
    if (onDismiss == null) {
      return WarningNotice(icon: icon, title: text.title, body: text.body);
    }
    return WarningNotice.floating(
      icon: icon,
      title: text.title,
      body: text.body,
      onDismiss: onDismiss,
    );
  }
}

/// The wider search arrives sooner than anything within the rider's limits:
/// how much sooner, at what cost, and a button to show those routes.
///
/// With [onDismiss] it floats, for laying over the graph.
class FasterRoutesNotice extends StatelessWidget {
  const FasterRoutesNotice({
    super.key,
    required this.fast,
    required this.beaten,
    required this.count,
    required this.limits,
    required this.onShow,
    this.onDismiss,
  });

  /// The soonest to arrive of the routes on offer.
  final Itinerary fast;

  /// The route within the limits that [fast] arrives before.
  final Itinerary beaten;

  /// How many routes [onShow] adds.
  final int count;
  final StreetLegLimits limits;
  final VoidCallback onShow;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final text = fasterRoutesNoticeText(
      fast: fast,
      beaten: beaten,
      limits: limits,
    );
    final action = _ShowButton(
      label: count == 1 ? 'Show 1 faster route' : 'Show $count faster routes',
      onTap: onShow,
    );
    final onDismiss = this.onDismiss;
    if (onDismiss == null) {
      return WarningNotice(
        icon: LucideIcons.zap,
        title: text.title,
        body: text.body,
        action: action,
      );
    }
    return WarningNotice.floating(
      icon: LucideIcons.zap,
      title: text.title,
      body: text.body,
      action: action,
      onDismiss: onDismiss,
    );
  }
}

class _ShowButton extends StatelessWidget {
  const _ShowButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(LucideIcons.eye, size: 14, color: accent),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Over a route past the rider's limits, in the list: one line per end that
/// ran over.
class OverrunTags extends StatelessWidget {
  const OverrunTags({super.key, required this.overruns});

  final List<StreetOverrun> overruns;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final overrun in overruns)
            Row(
              children: [
                Icon(
                  getLegIcon(overrun.mode),
                  size: 14,
                  color: AppColors.alertIcon,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    overrunTagText(overrun),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.black.withValues(alpha: 0.7),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
