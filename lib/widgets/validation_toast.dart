import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:oktoast/oktoast.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../theme/app_colors.dart';
import 'floating_nav_bar.dart';
import '../utils/app_log.dart';

const String _kLog = 'Toast';

/// The toast up now, until its timer closes it. Its own close clears it;
/// failing that its timer does, so a toast that was never built (no frames
/// while the app was hidden) can't keep every later warning out.
GlobalKey? _openToast;

/// How long a toast stays up.
const Duration _kToastShown = Duration(milliseconds: 2400);

/// How long a toast with an action stays up: long enough to read it and
/// reach the action.
const Duration _kActionToastShown = Duration(seconds: 5);

/// How long a toast with an action stays up while a screen reader is on:
/// the rider has to find the action by swiping to it, which takes far
/// longer than seeing it.
const Duration _kAccessibleActionToastShown = Duration(seconds: 30);

/// How tall a toast of one or two lines is, about, and the room kept
/// between it and what it stands clear of.
const double _kToastHeight = 64;
const double _kToastGap = 10;

/// The amber of a warning toast's icon.
const Color _kWarningColor = Color.fromARGB(255, 228, 164, 0);

/// Warns about [message] at the foot of the screen: something the rider
/// asked for did not happen.
void showValidationToast(BuildContext context, String message) {
  _showToast(context, message, kind: _ToastKind.warning);
}

/// Confirms [message] at the foot of the screen: something the rider asked
/// for did happen. With [actionLabel], the toast carries one action ("Undo",
/// "Not this trip") that runs [onAction] and closes it.
void showConfirmationToast(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
}) {
  _showToast(
    context,
    message,
    kind: _ToastKind.confirmation,
    actionLabel: actionLabel,
    onAction: onAction,
  );
}

enum _ToastKind { warning, confirmation }

void _showToast(
  BuildContext context,
  String message, {
  required _ToastKind kind,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  if (_openToast != null) {
    // A toast with an action must not be lost behind an earlier one.
    if (actionLabel == null) {
      AppLog.info(_kLog, 'Left out a ${kind.name}: another toast is up');
      return;
    }
    dismissAllToast();
  }
  AppLog.info(_kLog, 'Showing a ${kind.name}');

  final screenReaderOn =
      MediaQuery.maybeAccessibleNavigationOf(context) ?? false;
  // The toast appears away from the screen reader's focus, so nothing reads
  // it out by itself. Android announces it as a live region (see
  // [_DismissableToast]) and no longer supports announcements; elsewhere it
  // is announced.
  final view = View.maybeOf(context);
  if (view != null && (MediaQuery.maybeSupportsAnnounceOf(context) ?? false)) {
    SemanticsService.sendAnnouncement(
      view,
      message,
      Directionality.maybeOf(context) ?? TextDirection.ltr,
    );
  }

  final position = _positionClearOf(context);
  final toastKey = GlobalKey<_DismissableToastState>();
  _openToast = toastKey;
  showToastWidget(
    _DismissableToast(
      key: toastKey,
      accentColor: switch (kind) {
        _ToastKind.warning => _kWarningColor,
        _ToastKind.confirmation => AppColors.accentOf(context),
      },
      icon: switch (kind) {
        _ToastKind.warning => LucideIcons.triangleAlert,
        _ToastKind.confirmation => LucideIcons.circleCheck,
      },
      message: message,
      actionLabel: actionLabel,
      onAction: onAction,
      onRequestClose: () {
        // Takes every toast with it, so none is up any more.
        dismissAllToast();
        _openToast = null;
      },
    ),
    position: position,
    handleTouch: true,
    duration: const Duration(days: 1),
  );

  final shown = switch ((actionLabel != null, screenReaderOn)) {
    (false, _) => _kToastShown,
    (true, false) => _kActionToastShown,
    (true, true) => _kAccessibleActionToastShown,
  };
  Future.delayed(shown, () {
    final toast = toastKey.currentState;
    if (toast != null) {
      toast.close();
    } else if (_openToast == toastKey) {
      AppLog.info(_kLog, 'A toast went without closing');
      _openToast = null;
    }
  });
}

/// Just above the floating nav bar, on a tab and off one alike, so it
/// never covers the bar; and above what showed it, when that is lower down
/// still. A save button in a bar beside Open would otherwise have its own
/// toast over Open while the rider reaches for it.
ToastPosition _positionClearOf(BuildContext context) {
  final clearOfNav =
      FloatingNavBar.reservedHeight +
      (MediaQuery.maybeViewPaddingOf(context)?.bottom ?? 0) +
      _kToastGap;
  final base = ToastPosition(
    align: Alignment.bottomCenter,
    offset: -clearOfNav,
  );
  final box = context.findRenderObject();
  final screen = MediaQuery.maybeSizeOf(context);
  if (screen == null || box is! RenderBox || !box.hasSize || !box.attached) {
    return base;
  }
  final top = box.localToGlobal(Offset.zero).dy;
  // Only something low enough for the toast to land on is stood clear of:
  // what showed it may fill the screen.
  if (top < screen.height - clearOfNav - _kToastHeight) return base;
  final aboveCaller = screen.height - top + _kToastGap;
  return ToastPosition(
    align: Alignment.bottomCenter,
    offset: -(aboveCaller > clearOfNav ? aboveCaller : clearOfNav),
  );
}

class _DismissableToast extends StatefulWidget {
  const _DismissableToast({
    super.key,
    required this.accentColor,
    required this.icon,
    required this.message,
    required this.onRequestClose,
    this.actionLabel,
    this.onAction,
  });

  final Color accentColor;
  final IconData icon;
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
    // Like a snack bar: its own node, read out as it appears, and dismissible
    // from the screen reader's actions.
    //
    // Only its action takes a tap: the rest lets taps through to what is
    // under it, so a toast never stands between the rider and a button for
    // the seconds it is up. It closes by itself.
    return Semantics(
      container: true,
      liveRegion: true,
      onDismiss: close,
      child: _PassThrough(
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
              icon: widget.icon,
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
      ),
    );
  }
}

class _ToastCard extends StatelessWidget {
  const _ToastCard({
    required this.accentColor,
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final Color accentColor;
  final IconData icon;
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
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      accentColor.withValues(alpha: 0.15),
                      accentColor.withValues(alpha: 0),
                    ],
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
                Icon(icon, color: accentColor, size: 18),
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
                    excludeFromSemantics: true,
                    child: Semantics(
                      // Its own node: merged into the toast, the whole
                      // message would read as the action's button.
                      container: true,
                      button: true,
                      label: label,
                      onTap: onAction,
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

/// Hit only where something in [child] listens for the pointer (the
/// action): everywhere else taps go through to what is under the toast.
class _PassThrough extends SingleChildRenderObjectWidget {
  const _PassThrough({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderPassThrough();
}

class _RenderPassThrough extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    // The card's decoration and text take a hit as much as the action does,
    // so the test is run on the side, and only kept where it reached a
    // listener.
    final probe = BoxHitTestResult();
    if (!super.hitTest(probe, position: position)) return false;
    final listens = probe.path.any(
      (entry) => entry.target is RenderPointerListener,
    );
    return listens && super.hitTest(result, position: position);
  }
}
