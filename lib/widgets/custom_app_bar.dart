import 'package:transportia/widgets/pressable_highlight.dart';
import 'package:flutter/widgets.dart';

import '../theme/ui_icons.dart';
import '../navigation/routes.dart';
import '../theme/app_colors.dart';
import '../theme/text_formats.dart';

/// How long the bar's title takes to fade in or out.
const Duration _kTitleFade = Duration(milliseconds: 150);

class CustomAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;

  /// A line under the title; none where null.
  final Widget? subtitle;

  /// Optional action pinned to the right of the bar, opposite the back
  /// button.
  final Widget? trailing;

  /// False for a screen presented as a tab, which has nothing to go back to.
  final bool showBack;

  /// False while the page's own large title is in view, so the name is not
  /// shown twice; it fades in once that title scrolls away.
  final bool titleVisible;

  /// Around the bar: less at the end for buttons with room of their own.
  final EdgeInsets padding;

  const CustomAppBar({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.showBack = true,
    this.titleVisible = true,
    this.padding = const EdgeInsets.all(12),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: SizedBox(
        height: preferredSize.height,
        width: double.infinity,
        child: NavigationToolbar(
          middleSpacing: 8,
          leading: showBack
              ? Center(
                  widthFactor: 1,
                  child: PressableHighlight(
                    // The same back as the system's, so a screen's
                    // BackStep is asked first.
                    onPressed: context.goBack,
                    borderRadius: BorderRadius.circular(22),
                    enableHaptics: false,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          UiIcons.back,
                          size: 20,
                          color: AppColors.accentOf(context),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Back',
                          style: TextFormats.callout.copyWith(
                            color: AppColors.accentOf(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : null,
          // Shrunk to the room between the two sides rather than run into
          // them: with large text, or a bar with several actions.
          middle: AnimatedOpacity(
            opacity: titleVisible ? 1 : 0,
            duration: _kTitleFade,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextFormats.headline.copyWith(
                      color: AppColors.black,
                    ),
                  ),
                  ?subtitle,
                ],
              ),
            ),
          ),
          trailing: trailing == null
              ? null
              : Center(widthFactor: 1, child: trailing),
        ),
      ),
    );
  }

  @override
  Size get preferredSize => const Size.fromHeight(56.0);
}
