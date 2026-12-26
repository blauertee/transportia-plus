import 'package:flutter/widgets.dart';

import '../models/routing_params.dart';
import '../providers/trip_task.dart';
import '../services/transitous_geocode_service.dart';
import '../utils/app_log.dart';

/// What another tab is asked to come forward with.
///
/// A tab is always there and never waiting to answer, so it is not opened
/// like a screen: it is gone to ([GoToTab.goToTab]).
sealed class TabRequest {
  const TabRequest();
}

/// The routing tab with [params] filled in. An end left out is asked for
/// right away.
///
/// Not searched for unless [search] says so: a rider whose connection has
/// just broken is the last person to hand a fixed answer to. They may want
/// a different destination, a later train, or to walk it.
class PlanJourney extends TabRequest {
  const PlanJourney(this.params, {this.task, this.search = false});

  final RoutingParams params;

  /// What the next search from there is part of; the usual [PlanTrip] when
  /// null.
  final TripTask? task;

  /// Searched for at once, with the results over the tab: back then lands
  /// where the search can be changed. For a trip the rider asked to see
  /// again, or a place they were sent.
  final bool search;
}

/// The timetables tab with [stop] picked.
class ShowTimetable extends TabRequest {
  const ShowTimetable(this.stop);

  final TransitousLocationSuggestion stop;
}

/// The settings tab.
class OpenSettings extends TabRequest {
  const OpenSettings();
}

/// The tabs, in nav bar order.
enum AppTab { routing, timetables, trips, settings }

/// [tab] as it was left, with nothing asked of it.
class ShowTab extends TabRequest {
  const ShowTab(this.tab);

  final AppTab tab;
}

/// Who hears [TabRequest]s: the one [TabHost] over each navigator's tabs.
final Expando<ValueChanged<TabRequest>> _hosts = Expando('tab hosts');

/// Around the tabs: hears what they are asked for, wherever it is from.
class TabHost extends StatefulWidget {
  const TabHost({super.key, required this.onRequest, required this.child});

  final ValueChanged<TabRequest> onRequest;
  final Widget child;

  @override
  State<TabHost> createState() => _TabHostState();
}

class _TabHostState extends State<TabHost> {
  late final NavigatorState _navigator = Navigator.of(context);

  @override
  void initState() {
    super.initState();
    _hosts[_navigator] = _heard;
  }

  @override
  void dispose() {
    if (_hosts[_navigator] == _heard) _hosts[_navigator] = null;
    super.dispose();
  }

  void _heard(TabRequest request) => widget.onRequest(request);

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Going to a tab from wherever the rider is.
extension GoToTab on BuildContext {
  /// Closes every open screen, then brings the tab [request] is for
  /// forward with it. In that order: the tab may answer by opening a
  /// screen of its own, which closing afterwards would take with it.
  void goToTab(TabRequest request) => Navigator.of(this).goToTab(request);
}

/// [GoToTab.goToTab] where there is no context, only the navigator.
extension GoToTabOnNavigator on NavigatorState {
  /// See [GoToTab.goToTab].
  void goToTab(TabRequest request) {
    popUntil((route) => route.isFirst);
    final host = _hosts[this];
    if (host == null) {
      AppLog.warning('Navigation', 'No tabs here for ${request.runtimeType}');
      return;
    }
    host(request);
  }
}
