import 'package:flutter/widgets.dart';
import 'package:oktoast/oktoast.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../theme/app_colors.dart';

bool _globalToastOpen = false;

/// How long a toast stays up.
const Duration _kToastShown = Duration(milliseconds: 2400);

/// How long a toast with an action stays up: long enough to read it and
/// reach the action.
const Duration _kActionToastShown = Duration(seconds: 5);

/// Shows [message] at the foot of the screen. With [actionLabel], the toast
/// carries one action ("Undo", "Not this trip") that runs [onAction] and
/// closes it.
void showValidationToast(
  BuildContext context,
  String message, {
  Color accentColor = const Color.fromARGB(255, 228, 164, 0),
  String? actionLabel,
  VoidCallback? onAction,
}) {
  if (_globalToastOpen) {
    // A toast with an action must not be lost behind an earlier one.
    if (actionLabel == null) return;
    dismissAllToast();
  }
  _globalToastOpen = true;

  final toastKey = GlobalKey<_DismissableToastState>();
  showToastWidget(
    _DismissableToast(
      key: toastKey,
      accentColor: accentColor,
      message: message,
      actionLabel: actionLabel,
      onAction: onAction,
      onRequestClose: () {
        dismissAllToast();
        _globalToastOpen = false;
      },
    ),
    position: ToastPosition.bottom,
    handleTouch: true,
    duration: const Duration(days: 1),
  );

  Future.delayed(actionLabel == null ? _kToastShown : _kActionToastShown, () {
    toastKey.currentState?.close();
  });
}

class _DismissableToast extends StatefulWidget {
  const _DismissableToast({
    super.key,
    required this.accentColor,
    required this.message,
    required this.onRequestClose,
    this.actionLabel,
    this.onAction,
  });

  final Color accentColor;
  final String message;
  final VoidCallback onRequestClose;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  State<_DismissableToast> createState() => _DismissableToastState();
}

class _DismissableToastState extends State<_DismissableToast> {
  bool _closing = false;

  void close() {
    if (_closing) return;
    setState(() => _closing = true);
    Future.delayed(const Duration(milliseconds: 220), widget.onRequestClose);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: close,
      behavior: HitTestBehavior.opaque,
      child: AnimatedSlide(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        offset: _closing ? const Offset(0, 0.2) : Offset.zero,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          opacity: _closing ? 0.0 : 1.0,
          child: _ToastCard(
            accentColor: widget.accentColor,
            message: widget.message,
            actionLabel: widget.actionLabel,
            onAction: widget.onAction == null
                ? null
                : () {
                    widget.onAction!();
                    close();
                  },
          ),
        ),
      ),
    );
  }
}

class _ToastCard extends StatelessWidget {
  const _ToastCard({
    required this.accentColor,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final Color accentColor;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(14);
    return Container(
      decoration: BoxDecoration(
        color: AppColors.white.withValues(alpha: 0.93),
        borderRadius: borderRadius,
        border: Border.all(color: AppColors.hairline),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: borderRadius,
                  gradient: const LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [Color(0x26FF8A00), Color(0x00FF8A00)],
                    stops: [0.0, 0.28],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(LucideIcons.triangleAlert, color: accentColor, size: 18),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    message,
                    style: TextStyle(
                      color: AppColors.black,
                      fontSize: 15,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
                if (actionLabel case final label?) ...[
                  const SizedBox(width: 6),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onAction,
                    child: Semantics(
                      button: true,
                      label: label,
                      excludeSemantics: true,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 10,
                        ),
                        child: Text(
                          label,
                          style: TextStyle(
                            color: AppColors.accentOf(context),
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
