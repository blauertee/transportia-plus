import 'package:flutter/widgets.dart';

import '../utils/app_log.dart';

const String _kLog = 'Navigation';

/// Writes every screen, sheet and dialog opened and closed to [AppLog], so
/// a log shows where the rider went.
///
/// Routes are named by the helpers in `routes.dart`: a screen by its
/// widget's type, a sheet or dialog by its label. Neither holds anything
/// the rider typed or picked.
class NavigationLog extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    AppLog.info(
      _kLog,
      previousRoute == null
          ? 'open ${routeName(route)}'
          : 'open ${routeName(route)} over ${routeName(previousRoute)}',
    );
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    AppLog.info(
      _kLog,
      previousRoute == null
          ? 'close ${routeName(route)}'
          : 'close ${routeName(route)}, back to ${routeName(previousRoute)}',
    );
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    AppLog.info(
      _kLog,
      'replace ${routeName(oldRoute)} with ${routeName(newRoute)}',
    );
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    AppLog.info(_kLog, 'remove ${routeName(route)}');
  }

  /// The name `routes.dart` gave [route]; its type for any other, and
  /// `home` for the first one, which the app shell names `/`.
  static String routeName(Route<dynamic>? route) {
    if (route == null) return 'nothing';
    final name = route.settings.name;
    if (name == null || name.isEmpty) return route.runtimeType.toString();
    return name == Navigator.defaultRouteName ? 'home' : name;
  }
}
