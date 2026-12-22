import 'package:flutter/widgets.dart';

import '../../theme/app_colors.dart';
import '../../theme/text_formats.dart';

/// How long a button takes to dim under a finger, and to come back.
const Duration _kPressFade = Duration(milliseconds: 120);

/// Under this, a button is hard to hit.
const double _kMinHeight = 48;

enum _Look { primary, secondary, destructive }

/// A filled button, on a screen, a card, a sheet or a dialog.
///
/// It fills the width it is given, grows with its label rather than cutting
/// it, dims while pressed and is read out as a button. A null [onTap] shows
/// it switched off. For an action that is only words, see `TextAction`.
class AppButton extends StatefulWidget {
  /// What the view is there to do: one to a view.
  const AppButton.primary({
    super.key,
    required this.label,
    this.icon,
    required this.onTap,
  }) : _look = _Look.primary;

  /// The way out or the other way on, beside a primary button.
  const AppButton.secondary({
    super.key,
    required this.label,
    this.icon,
    required this.onTap,
  }) : _look = _Look.secondary;

  /// A primary button that deletes something.
  const AppButton.destructive({
    super.key,
    required this.label,
    this.icon,
    required this.onTap,
  }) : _look = _Look.destructive;

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final _Look _look;

  @override
  State<AppButton> createState() => _AppButtonState();
}

class _AppButtonState extends State<AppButton> {
  bool _pressed = false;

  void _press(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final onTap = widget.onTap;
    final icon = widget.icon;
    final (fill, ink) = switch (widget._look) {
      _Look.primary => (AppColors.accentOf(context), AppColors.onFill),
      _Look.secondary => (AppColors.controlFill, AppColors.black),
      _Look.destructive => (AppColors.destructive, AppColors.onFill),
    };
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onTapDown: onTap == null ? null : (_) => _press(true),
        // Null with the rest, or a button that is off still reads as tappable.
        onTapUp: onTap == null ? null : (_) => _press(false),
        onTapCancel: onTap == null ? null : () => _press(false),
        child: AnimatedOpacity(
          opacity: onTap == null
              ? 0.4
              : _pressed
              ? 0.6
              : 1,
          duration: _kPressFade,
          child: Container(
            constraints: const BoxConstraints(minHeight: _kMinHeight),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(12),
            ),
            // As wide as it is given, but only as tall as it needs.
            child: Center(
              heightFactor: 1,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 18, color: ink),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      widget.label,
                      textAlign: TextAlign.center,
                      style: TextFormats.subheadlineSemibold.copyWith(
                        color: ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
