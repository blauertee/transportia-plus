import 'package:flutter/widgets.dart';

import '../theme/ui_icons.dart';
import '../models/itinerary.dart';
import '../navigation/routes.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../utils/color_utils.dart';
import 'bottom_overlay_card.dart';
import 'pressable_highlight.dart';
import 'route_badge_pill.dart';
import 'skeletons/skeleton_shimmer.dart';
import '../theme/text_formats.dart';

/// Opens an [ActionSheet] and runs the option picked in it, once the sheet
/// is closed.
Future<void> showActionSheet(BuildContext context, ActionSheet sheet) async {
  final action = await context.open(sheet);
  action?.call();
}

/// A sheet of [options] under [title]: the actions on something the rider
/// tapped. It answers with what the picked one does, for [showActionSheet]
/// to run.
///
/// [leading] sits before the title, as a ride's line badge does. [label]
/// names the sheet to a screen reader and in the log, so it is a fixed
/// text ("Ride actions"), never the title: that often names a place.
/// The header's text is read out on its own.
class ActionSheet extends StatelessWidget with Sheet<VoidCallback> {
  const ActionSheet({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    required this.label,
    required this.options,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final String label;
  final List<SheetOption> options;

  @override
  String get routeLabel => label;

  @override
  Widget build(BuildContext context) => ActionSheetCard(
    title: title,
    subtitle: subtitle,
    leading: leading,
    options: [
      for (final option in options)
        option.tapping((action) => answer(context, action)),
    ],
  );
}

/// The card every action sheet is drawn in: a header naming what was
/// tapped, then one row per action, each under a hairline running the
/// card's full width.
class ActionSheetCard extends StatelessWidget {
  const ActionSheetCard({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    required this.options,
    this.last,
  });

  final String title;

  /// A line under [title], muted: when and where, for a ride.
  final String? subtitle;
  final Widget? leading;
  final List<Widget> options;

  /// One more after [options], in view however far those scroll.
  final Widget? last;

  static const double _radius = 24;
  static const double _foot = 6;

  @override
  Widget build(BuildContext context) {
    final rule = Container(height: 1, color: AppColors.hairline);
    return BottomOverlayCard(
      onDismiss: context.goBack,
      showClose: false,
      padding: EdgeInsets.zero,
      maxHeightFactor: 0.85,
      child: Flexible(
        child: ClipRRect(
          // The last row's highlight keeps to the card's rounded corners.
          borderRadius: const BorderRadius.vertical(
            bottom: Radius.circular(_radius),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(context),
              // Scrolls where large text leaves no room for every option.
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final option in options) ...[rule, option],
                      if (last == null) const SizedBox(height: _foot),
                    ],
                  ),
                ),
              ),
              if (last case final last?) ...[
                rule,
                last,
                const SizedBox(height: _foot),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final subtitle = this.subtitle;
    final leading = this.leading;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 10, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (leading != null) ...[leading, const SizedBox(width: 8)],
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.heading,
                      ),
                    ),
                  ],
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(subtitle, style: AppText.bodyMuted),
                ],
              ],
            ),
          ),
          Semantics(
            button: true,
            label: 'Close',
            child: PressableHighlight(
              onPressed: context.goBack,
              highlightColor: AppColors.accentOf(context),
              borderRadius: BorderRadius.circular(10),
              enableHaptics: false,
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(
                  UiIcons.close,
                  size: 16,
                  color: AppColors.black.withValues(alpha: 0.6),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// [ride]'s line badge in its feed's colours, the accent when it has none:
/// the badge a ride's action sheet leads with.
class SheetLineBadge extends StatelessWidget {
  const SheetLineBadge(this.ride, {super.key});

  final Leg ride;

  @override
  Widget build(BuildContext context) {
    final fill = lineColorOrAccent(context, ride.routeColor);
    return RouteBadgePill(
      label: ride.displayName ?? ride.routeShortName ?? '',
      background: fill,
      foreground: onLineColorOrAccent(ride.routeColor, ride.routeTextColor),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      format: TextFormats.bodyMedium,
    );
  }
}

/// One action in a sheet: an icon, a title and what it does.
class SheetOption extends StatelessWidget {
  const SheetOption({
    super.key,
    required IconData this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
    this.turnIcon = false,
  }) : leading = null,
       loading = false,
       destructive = false;

  /// An action that removes something: red, as a dialog's removal is, so it
  /// is never taken for one of the others.
  const SheetOption.destructive({
    super.key,
    required IconData this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
  }) : leading = null,
       turnIcon = false,
       loading = false,
       destructive = true;

  /// An action still waiting on what it needs, as a share link on the
  /// planner: its title, with a shimmer where it will say what it does,
  /// and not yet tappable.
  const SheetOption.loading({
    super.key,
    required IconData this.icon,
    required this.title,
  }) : leading = null,
       subtitle = null,
       onTap = null,
       turnIcon = false,
       loading = true,
       destructive = false;

  /// Led by [leading] instead of one of the app's line icons.
  const SheetOption.led({
    super.key,
    required Widget this.leading,
    required this.title,
    this.subtitle,
    required this.onTap,
  }) : icon = null,
       turnIcon = false,
       loading = false,
       destructive = false;

  const SheetOption._({
    super.key,
    required this.icon,
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.onTap,
    required this.turnIcon,
    required this.loading,
    required this.destructive,
  });

  /// This option, handing what it does to [run] when tapped instead of
  /// doing it.
  SheetOption tapping(ValueChanged<VoidCallback> run) {
    final action = onTap;
    return SheetOption._(
      key: key,
      icon: icon,
      leading: leading,
      title: title,
      subtitle: subtitle,
      onTap: action == null ? null : () => run(action),
      turnIcon: turnIcon,
      loading: loading,
      destructive: destructive,
    );
  }

  final IconData? icon;
  final Widget? leading;
  final String title;

  /// What the action does, when its title alone does not say.
  final String? subtitle;

  /// The icon turned upside down: the split glyph for "backup from here",
  /// whose paths then fork on from the point above, as in the itinerary.
  final bool turnIcon;

  /// Null when this way of sharing does not work for the trip.
  final VoidCallback? onTap;

  /// Waiting on what the action needs: drawn at full strength, so it reads
  /// as coming rather than unavailable, but not tappable yet.
  final bool loading;

  /// See [SheetOption.destructive].
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final subtitle = this.subtitle;
    final row = Opacity(
      opacity: onTap == null && !loading ? 0.4 : 1,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 13, 18, 13),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              // Level with the title's first line.
              padding: const EdgeInsets.only(top: 1),
              child:
                  leading ??
                  RotatedBox(
                    quarterTurns: turnIcon ? 2 : 0,
                    child: Icon(
                      icon,
                      size: 20,
                      color: destructive ? AppColors.destructive : accent,
                    ),
                  ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: destructive
                        ? AppText.body.copyWith(color: AppColors.destructive)
                        : AppText.body,
                  ),
                  if (loading) ...[
                    const SizedBox(height: 6),
                    const _SubtitleShimmer(),
                  ] else if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(subtitle, style: AppText.bodyMuted),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return Semantics(
      button: true,
      enabled: onTap != null,
      hint: loading ? 'Loading' : null,
      // Inside the highlight even when it cannot be tapped, so every row
      // takes the same padding and they line up.
      child: IgnorePointer(
        ignoring: onTap == null,
        child: PressableHighlight(
          onPressed: onTap ?? () {},
          borderRadius: BorderRadius.zero,
          child: row,
        ),
      ),
    );
  }
}

/// Where an option's subtitle will be, while it waits.
class _SubtitleShimmer extends StatelessWidget {
  const _SubtitleShimmer();

  @override
  Widget build(BuildContext context) => SkeletonShimmer(
    child: Container(
      width: 180,
      height: 12,
      decoration: BoxDecoration(
        color: const Color(0xFF000000),
        borderRadius: BorderRadius.circular(6),
      ),
    ),
  );
}
