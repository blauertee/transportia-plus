import 'package:flutter/widgets.dart';

import 'navigation_log.dart';

/// Keeps track of what is open, bottom first, for the status debug builds
/// write for tests: a navigator has no public list of its routes.
class OpenRoutes extends NavigatorObserver {
  final List<Route<dynamic>> _routes = [];

  /// What `NavigationLog` calls each open screen, sheet and dialog.
  List<String> get names => [
    for (final route in _routes) NavigationLog.routeName(route),
  ];

  /// Whether the top one is still on its way in, or one above it on its
  /// way out.
  bool get isMoving {
    final top = _routes.lastOrNull;
    return top is TransitionRoute &&
        ((top.animation?.isAnimating ?? false) ||
            (top.secondaryAnimation?.isAnimating ?? false));
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes.add(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes.remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes.remove(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final at = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (newRoute == null) return;
    if (at < 0) {
      _routes.add(newRoute);
    } else {
      _routes[at] = newRoute;
    }
  }
}
