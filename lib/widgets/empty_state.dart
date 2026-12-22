import 'package:flutter/widgets.dart';

import '../theme/app_colors.dart';
import '../theme/text_formats.dart';

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.padding = EdgeInsets.zero,
    this.titleStyle,
    this.subtitleStyle,
    this.textAlign = TextAlign.center,
    this.spacing = 8,
    this.iconSpacing = 24,
  });

  final String title;
  final String? subtitle;
  final Widget? icon;
  final EdgeInsetsGeometry padding;
  final TextStyle? titleStyle;
  final TextStyle? subtitleStyle;
  final TextAlign textAlign;
  final double spacing;
  final double iconSpacing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[icon!, SizedBox(height: iconSpacing)],
          Text(
            title,
            textAlign: textAlign,
            style:
                titleStyle ??
                TextFormats.headline.copyWith(color: AppColors.black),
          ),
          if (subtitle != null) ...[
            SizedBox(height: spacing),
            Text(
              subtitle!,
              textAlign: textAlign,
              style:
                  subtitleStyle ??
                  TextFormats.bodyMedium.copyWith(
                    color: AppColors.black.withValues(alpha: 0.4),
                  ),
            ),
          ],
        ],
      ),
    );
  }
}
