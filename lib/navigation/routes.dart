import 'package:flutter/widgets.dart';

/// How long a screen takes to slide in, and to slide back out on a pop.
const Duration _kScreenSlideDuration = Duration(milliseconds: 300);

/// How long a sheet takes to fade in and out.
const Duration _kSheetFadeDuration = Duration(milliseconds: 180);

/// Fully transparent: a sheet floats over the screen it was opened from, and
/// its own card dims what is behind it where it wants to.
const Color _kSheetBarrierColor = Color(0x00000000);

/// How far a dialog dims the screen behind it: as far as an action sheet's
/// card dims it, so the two read as one family.
const Color _kDialogBarrierColor = Color(0x66000000);

/// How large a dialog starts as it fades in, grown to its size.
const double _kDialogStartScale = 0.96;

/// The one way to put something on the navigator: [openScreen] for a screen,
/// [openSheet] for a sheet over the current screen, [openDialog] for a
/// dialog in the middle of it.
///
/// Every screen opens and pops the same way, so back feels the same
/// everywhere. What a screen can undo before it is left belongs in a
/// [BackStep], not in a route of its own.
extension OpenOnNavigator on NavigatorState {
  /// Slides [screen] in from the right; back slides it out again.
  Future<T?> openScreen<T>(Widget screen) => push<T>(
    ScreenRoute<T>(builder: (_) => screen, settings: _screenSettings(screen)),
  );

  /// Opens [screen] in place of the current one, so back skips what it
  /// replaced: a loading screen, for one, that has nothing left to show.
  Future<T?> replaceScreen<T>(Widget screen) => pushReplacement<T, Object?>(
    ScreenRoute<T>(builder: (_) => screen, settings: _screenSettings(screen)),
  );

  /// Shows [screen] in place of the current one at once, with no slide:
  /// the same screen showing something else, as switching between a trip's
  /// plans is. Back slides it out as it would the screen it replaced.
  Future<T?> swapScreen<T>(Widget screen) => pushReplacement<T, Object?>(
    ScreenRoute<T>(
      builder: (_) => screen,
      settings: _screenSettings(screen),
      slidesIn: false,
    ),
  );

  /// Fades a sheet in over the current screen.
  ///
  /// [builder] is given the sheet's own context, which closes it with
  /// `Navigator.of(sheetContext).pop(result)`. A screen opened from inside
  /// the sheet goes on top of it, so back from that screen comes back to the
  /// sheet.
  ///
  /// [dismissible]: a tap outside the sheet closes it. Off for sheets whose
  /// outside is still meant to be used, or that close themselves.
  ///
  /// [label] also names the sheet in the log (see `NavigationLog`), so it
  /// is a fixed text, never a place or anything else the rider picked.
  Future<T?> openSheet<T>({
    required String label,
    required WidgetBuilder builder,
    bool dismissible = true,
  }) => push<T>(
    RawDialogRoute<T>(
      settings: RouteSettings(name: 'sheet "$label"'),
      barrierDismissible: dismissible,
      barrierLabel: label,
      barrierColor: _kSheetBarrierColor,
      transitionDuration: _kSheetFadeDuration,
      pageBuilder: (context, _, _) => builder(context),
      transitionBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );

  /// Fades a dialog in over the dimmed current screen, an
  /// `OverlayDialogCard`; a tap outside the card closes it.
  ///
  /// [builder] is given the dialog's own context, which closes it with
  /// `Navigator.of(dialogContext).pop(result)`.
  ///
  /// [label] names the dialog in the log, as [openSheet]'s does.
  Future<T?> openDialog<T>({
    required String label,
    required WidgetBuilder builder,
  }) => push<T>(
    RawDialogRoute<T>(
      settings: RouteSettings(name: 'dialog "$label"'),
      barrierDismissible: true,
      barrierLabel: label,
      barrierColor: _kDialogBarrierColor,
      transitionDuration: _kSheetFadeDuration,
      pageBuilder: (context, _, _) => builder(context),
      transitionBuilder: (_, animation, _, child) {
        final eased = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return FadeTransition(
          opacity: eased,
          child: ScaleTransition(
            scale: Tween<double>(
              begin: _kDialogStartScale,
              end: 1,
            ).animate(eased),
            child: child,
          ),
        );
      },
    ),
  );
}

/// A screen's route named by its widget's type, which `NavigationLog`
/// writes: the type says which screen it is without what it shows.
RouteSettings _screenSettings(Widget screen) =>
    RouteSettings(name: screen.runtimeType.toString());

/// [OpenOnNavigator] from wherever a context is to hand.
extension OpenFromContext on BuildContext {
  /// See [OpenOnNavigator.openScreen].
  Future<T?> openScreen<T>(Widget screen) =>
      Navigator.of(this).openScreen<T>(screen);

  /// See [OpenOnNavigator.replaceScreen].
  Future<T?> replaceScreen<T>(Widget screen) =>
      Navigator.of(this).replaceScreen<T>(screen);

  /// See [OpenOnNavigator.swapScreen].
  Future<T?> swapScreen<T>(Widget screen) =>
      Navigator.of(this).swapScreen<T>(screen);

  /// See [OpenOnNavigator.openSheet].
  Future<T?> openSheet<T>({
    required String label,
    required WidgetBuilder builder,
    bool dismissible = true,
  }) => Navigator.of(
    this,
  ).openSheet<T>(label: label, builder: builder, dismissible: dismissible);

  /// See [OpenOnNavigator.openDialog].
  Future<T?> openDialog<T>({
    required String label,
    required WidgetBuilder builder,
  }) => Navigator.of(this).openDialog<T>(label: label, builder: builder);
}

/// A screen sliding in from the right over the one it was opened from,
/// which stays where it is. Back slides it out the way it came.
///
/// Opened through [OpenOnNavigator.openScreen]; public only so the app's
/// first route can be one too.
class ScreenRoute<T> extends PageRoute<T> {
  ScreenRoute({required this.builder, super.settings, this.slidesIn = true});

  final WidgetBuilder builder;

  /// False for a screen swapped in for another ([OpenOnNavigator.swapScreen]):
  /// it is there at once, and only slides out on back.
  final bool slidesIn;

  static final Animatable<Offset> _slideIn = Tween<Offset>(
    begin: const Offset(1, 0),
    end: Offset.zero,
  ).chain(CurveTween(curve: Curves.ease));

  @override
  Duration get transitionDuration =>
      slidesIn ? _kScreenSlideDuration : Duration.zero;

  @override
  Duration get reverseTransitionDuration => _kScreenSlideDuration;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => builder(context);

  /// Clipped to the screen before it moves: a carousel's neighbouring cards
  /// hang off its edges, and would otherwise be drawn over the screen
  /// underneath while this one slides.
  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => SlideTransition(
    position: animation.drive(_slideIn),
    child: ClipRect(child: child),
  );

  /// A field still focused on the screen being left would keep the keyboard
  /// up over the one coming back.
  @override
  bool didPop(T? result) {
    FocusManager.instance.primaryFocus?.unfocus();
    return super.didPop(result);
  }
}
