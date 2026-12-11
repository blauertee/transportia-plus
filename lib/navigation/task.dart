part of 'routes.dart';

/// What the rider is doing across several screens, such as finding a backup
/// for one ride of a trip, and what comes of it: an [R].
///
/// A task belongs to the screens it runs through, not to the app. Started
/// with [TasksFromContext.start], it goes along by itself to every screen,
/// sheet and dialog opened from them, where [TasksFromContext.task] reads
/// it. So going back past its first screen drops it, and no later search
/// can be mistaken for part of it. A task started within another is the one
/// its own screens see; back from them, the outer one is again.
///
/// A screen's answer goes to the screen that opened it; a task's result
/// goes to the screen that started the task ([finish]). Each run is a new
/// task object, which may hold what came of it so far.
abstract class Task<R extends Object> {
  Completer<R?>? _result;

  /// On top when the task was started, and again once it is over.
  Route<Object?>? _startedOver;

  Future<R?> _start(NavigatorState navigator, Openable<Object> first) {
    assert(_result == null, 'A task is started once; make a new one.');
    final result = _result = Completer<R?>();
    _startedOver = _topOf(navigator);
    unawaited(
      first
          ._openOn(navigator, task: this, answered: null)
          .then((_) => _settle(null)),
    );
    return result.future;
  }

  /// Ends the task with [result]: everything opened since it started
  /// closes, and whoever started it is handed the result.
  void finish(BuildContext context, R result) {
    final completer = _result;
    if (completer == null || completer.isCompleted) return;
    AppLog.info(_kLog, 'finished $runtimeType');
    _settle(result);
    Navigator.of(
      context,
    ).popUntil((route) => route == _startedOver || route.isFirst);
  }

  void _settle(R? result) {
    final completer = _result!;
    if (!completer.isCompleted) completer.complete(result);
  }
}

/// The route on top of [navigator], which keeps no public list of them.
Route<Object?> _topOf(NavigatorState navigator) {
  late Route<Object?> top;
  navigator.popUntil((route) {
    top = route;
    return true;
  });
  return top;
}

/// Starting a [Task], and reading the one a screen is part of.
extension TasksFromContext on BuildContext {
  /// Opens [first] as the start of [task], and waits for what comes of it:
  /// null when the rider went back past [first] without finishing.
  Future<R?> start<R extends Object>(Task<R> task, Openable<Object> first) =>
      task._start(Navigator.of(this), first);

  /// The [T] this screen is part of; null outside of one.
  T? task<T extends Task<Object>>() {
    final task = _RouteScope.of(this)?._task;
    return task is T ? task : null;
  }
}
