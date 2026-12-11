import 'dart:async';

import 'package:flutter/widgets.dart';

import '../utils/app_log.dart';

part 'task.dart';

const String _kLog = 'Navigation';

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

/// Something that can be put in front of the rider and that answers with an
/// [R]: a [Screen], a [Sheet], a [Dialog], or several in a row
/// ([ChainOpenables.followedBy]).
///
/// Opening one is calling a function: what it needs goes in through its
/// constructor, and [OpenFromContext.open] returns the one answer it gives.
/// Null always means the rider went back without one, so a screen with
/// nothing to pick from says so in its answer's type instead.
abstract interface class Openable<R extends Object> {
  Future<R?> _openOn(
    NavigatorState navigator, {
    required Task<Object>? task,
    required _Answered<R>? answered,
  });
}

/// What to do with an [answer] given on [route] before the route closes.
/// False keeps it open: the rider went back to it, or is to answer again.
typedef _Answered<R extends Object> =
    Future<bool> Function(R answer, Route<Object?> route);

/// A full screen, sliding in from the right. `Screen<Never>` has nothing to
/// answer: it is only looked at.
mixin Screen<R extends Object> on Widget implements Openable<R> {
  @override
  Future<R?> _openOn(
    NavigatorState navigator, {
    required Task<Object>? task,
    required _Answered<R>? answered,
  }) {
    final asker = _Asker<R>(answered);
    unawaited(navigator.push<R>(_screenRoute(this, asker: asker, task: task)));
    return asker.future;
  }

  /// Ends this screen with [answer], handing it to whoever opened it.
  /// [context] is this screen's own.
  void answer(BuildContext context, R answer) => _answerFrom(context, answer);

  /// Puts [next] in this screen's place: back skips this one, and whoever
  /// waits for this screen's answer gets [next]'s.
  ///
  /// [atOnce] leaves out the slide, for the same screen showing something
  /// else, as switching between a trip's plans is.
  void replaceWith(
    BuildContext context,
    Screen<R> next, {
    bool atOnce = false,
  }) {
    final route = _RouteScope.of(context);
    final navigator = route?.navigator;
    if (route == null || navigator == null || !route.isActive) return;
    final asker = route._asker;
    route._asker = null;
    final replacement = _screenRoute(
      next,
      asker: asker,
      task: route._task,
      slidesIn: !atOnce,
    );
    if (route.isCurrent) {
      unawaited(navigator.pushReplacement<R, Object?>(replacement));
    } else {
      navigator.replace<R>(oldRoute: route, newRoute: replacement);
    }
  }
}

/// A sheet fading in over the current screen, which closes on a tap
/// outside it. A screen opened from inside the sheet goes on top of it, so
/// back from that screen comes back to the sheet.
mixin Sheet<R extends Object> on Widget implements Openable<R> {
  /// Names the sheet to a screen reader and in the log, so it is a fixed
  /// text, never a place or anything else the rider picked.
  String get routeLabel;

  @override
  Future<R?> _openOn(
    NavigatorState navigator, {
    required Task<Object>? task,
    required _Answered<R>? answered,
  }) {
    final asker = _Asker<R>(answered);
    unawaited(
      navigator.push<R>(
        _OverlayRoute<R>(
          settings: RouteSettings(name: 'sheet "$routeLabel"'),
          barrierDismissible: true,
          barrierLabel: routeLabel,
          barrierColor: _kSheetBarrierColor,
          transitionDuration: _kSheetFadeDuration,
          pageBuilder: (_, _, _) => this,
          transitionBuilder: (_, animation, _, child) =>
              FadeTransition(opacity: animation, child: child),
        ).._for(asker, task),
      ),
    );
    return asker.future;
  }

  /// Closes this sheet with [answer], handing it to whoever opened it.
  /// [context] is this sheet's own.
  void answer(BuildContext context, R answer) => _answerFrom(context, answer);
}

/// A dialog fading in over the dimmed current screen, an
/// `OverlayDialogCard`; a tap outside the card closes it.
mixin Dialog<R extends Object> on Widget implements Openable<R> {
  /// Names the dialog, as [Sheet.routeLabel] does a sheet.
  String get routeLabel;

  @override
  Future<R?> _openOn(
    NavigatorState navigator, {
    required Task<Object>? task,
    required _Answered<R>? answered,
  }) {
    final asker = _Asker<R>(answered);
    unawaited(
      navigator.push<R>(
        _OverlayRoute<R>(
          settings: RouteSettings(name: 'dialog "$routeLabel"'),
          barrierDismissible: true,
          barrierLabel: routeLabel,
          barrierColor: _kDialogBarrierColor,
          transitionDuration: _kSheetFadeDuration,
          pageBuilder: (_, _, _) => this,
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
        ).._for(asker, task),
      ),
    );
    return asker.future;
  }

  /// Closes this dialog with [answer], handing it to whoever opened it.
  /// [context] is this dialog's own.
  void answer(BuildContext context, R answer) => _answerFrom(context, answer);
}

/// Opening several things in a row as if they were one.
extension ChainOpenables<A extends Object> on Openable<A> {
  /// This, and once it answered, what [next] makes of the answer, on top of
  /// it. The last one's answer closes them all and is the chain's answer;
  /// back goes one step at a time, with everything as it was left.
  ///
  /// [next] is the place to keep an answer even if the rider goes back
  /// afterwards. When it returns null there is nothing to go on with, and
  /// this stays open for another answer.
  Openable<B> followedBy<B extends Object>(
    FutureOr<Openable<B>?> Function(A answer) next,
  ) => _Chain<A, B>(this, next);
}

class _Chain<A extends Object, B extends Object> implements Openable<B> {
  const _Chain(this.first, this.next);

  final Openable<A> first;
  final FutureOr<Openable<B>?> Function(A answer) next;

  @override
  Future<B?> _openOn(
    NavigatorState navigator, {
    required Task<Object>? task,
    required _Answered<B>? answered,
  }) async {
    B? result;
    await first._openOn(
      navigator,
      task: task,
      answered: (answer, route) async {
        final following = await next(answer);
        // The rider may have gone back while it was worked out.
        if (following == null || !navigator.mounted || !route.isActive) {
          return false;
        }
        result = await following._openOn(
          navigator,
          task: task,
          answered: answered,
        );
        return result != null;
      },
    );
    return result;
  }
}

/// The one way to put something in front of the rider.
///
/// Every screen opens and closes the same way, so back feels the same
/// everywhere. What a screen can undo before it is left belongs in a
/// `BackStep`, not in a route of its own.
extension OpenFromContext on BuildContext {
  /// Opens [openable] and waits for its answer; null when the rider went
  /// back without giving one. What is opened belongs to the same [task] as
  /// the screen it is opened from.
  Future<R?> open<R extends Object>(Openable<R> openable) => openable._openOn(
    Navigator.of(this),
    task: _RouteScope.of(this)?._task,
    answered: null,
  );

  /// Back, as the system's back button does it: a `BackStep` is asked
  /// first, then this screen, sheet or dialog closes without an answer.
  void goBack() => unawaited(Navigator.of(this).maybePop());
}

/// [OpenFromContext.open] where there is no context, only the navigator.
extension OpenOnNavigator on NavigatorState {
  /// Opens [openable] on top of everything, as part of no task.
  Future<R?> open<R extends Object>(Openable<R> openable) =>
      openable._openOn(this, task: null, answered: null);
}

ScreenRoute<R> _screenRoute<R extends Object>(
  Screen<R> screen, {
  required _Asker<Object>? asker,
  required Task<Object>? task,
  bool slidesIn = true,
}) => ScreenRoute<R>(
  builder: (_) => screen,
  // Named by the widget's type, which `NavigationLog` writes: it says which
  // screen it is without what it shows.
  settings: RouteSettings(name: screen.runtimeType.toString()),
  slidesIn: slidesIn,
).._for(asker, task);

void _answerFrom(BuildContext context, Object answer) {
  final route = _RouteScope.of(context);
  if (route == null) {
    assert(false, 'Only what was opened with context.open can answer.');
    return;
  }
  unawaited(route._answer(answer));
}

/// Whoever opened something, waiting for its answer.
class _Asker<R extends Object> {
  _Asker(this._answered);

  /// What comes before closing on an answer: the rest of a chain.
  final _Answered<R>? _answered;
  final Completer<R?> _completer = Completer<R?>();

  Future<R?> get future => _completer.future;

  /// Whether more follows an answer before it is the final one.
  bool get isChained => _answered != null;

  Future<bool> takes(R answer, Route<Object?> route) async =>
      await _answered?.call(answer, route) ?? true;

  void settle(R? answer) {
    if (!_completer.isCompleted) _completer.complete(answer);
  }
}

/// A route [Openable]s open: it knows who waits for its answer, and which
/// task it is part of.
mixin _OpenedRoute<T> on ModalRoute<T> {
  /// Null for the app's first route, which nobody opened, and once another
  /// route took this one's place and answers for it.
  _Asker<Object>? _asker;
  Task<Object>? _task;

  /// An answer is on its way to the next step of a chain, so a second tap
  /// does not open that step twice.
  bool _isAnswering = false;

  void _for(_Asker<Object>? asker, Task<Object>? task) {
    _asker = asker;
    _task = task;
  }

  Future<void> _answer(Object answer) async {
    final asker = _asker;
    if (asker == null || !isActive || _isAnswering) return;
    if (asker.isChained) {
      _isAnswering = true;
      try {
        if (!await asker.takes(answer, this)) return;
      } finally {
        _isAnswering = false;
      }
      if (!isActive) return;
    }
    final navigator = this.navigator!;
    // Popped even when what followed this in a chain has just started to
    // slide out on top of it: the two then slide as one. Taken out instead,
    // this would stay in view under the other until that is gone.
    if (isCurrent) {
      navigator.pop<T>(answer as T);
    } else {
      navigator.removeRoute<T>(this, answer as T);
    }
  }

  @override
  void didComplete(T? result) {
    super.didComplete(result);
    _asker?.settle(result);
  }

  /// [child] with this route to be found from inside it.
  Widget _scoped(Widget child) => _RouteScope(route: this, child: child);
}

/// Lets what is inside a route find it.
class _RouteScope extends InheritedWidget {
  const _RouteScope({required this.route, required super.child});

  final _OpenedRoute<Object?> route;

  static _OpenedRoute<Object?>? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_RouteScope>()?.route;

  /// A route never changes what it is part of, so nobody needs telling.
  @override
  bool updateShouldNotify(_RouteScope oldWidget) => false;
}

/// A sheet's or a dialog's route.
class _OverlayRoute<T> extends RawDialogRoute<T> with _OpenedRoute<T> {
  _OverlayRoute({
    required super.pageBuilder,
    super.settings,
    super.barrierDismissible,
    super.barrierLabel,
    super.barrierColor,
    super.transitionDuration,
    super.transitionBuilder,
  });

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => _scoped(super.buildPage(context, animation, secondaryAnimation));
}

/// A screen sliding in from the right over the one it was opened from,
/// which stays where it is. Back slides it out the way it came.
///
/// Opened through [OpenFromContext.open]; public only so the app's first
/// route can be one too.
class ScreenRoute<T> extends PageRoute<T> with _OpenedRoute<T> {
  ScreenRoute({required this.builder, super.settings, this.slidesIn = true});

  final WidgetBuilder builder;

  /// False for a screen put in another's place at once
  /// ([Screen.replaceWith]): it only slides out on back.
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
  ) => _scoped(builder(context));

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
