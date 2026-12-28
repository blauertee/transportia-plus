import 'dart:async';

import 'package:flutter/cupertino.dart';
import '../navigation/back_step.dart';
import '../navigation/routes.dart';
import '../navigation/tabs.dart';
import '../providers/trip_task.dart';
import '../widgets/floating_nav_bar.dart';
import 'itinerary_list_screen.dart';
import 'map_screen.dart';
import 'saved_trips_screen.dart';
import 'timetables_screen.dart';
import 'settings_screen.dart';
import '../utils/app_log.dart';

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _currentIndex = 0;

  /// What the routing and timetables tabs were last asked to show.
  PlanJourney? _plan;
  ShowTimetable? _timetable;
  final ValueNotifier<bool> _mapCollapsedNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<double> _mapCollapseProgressNotifier =
      ValueNotifier<double>(0.0);
  final ValueNotifier<bool> _overlaysVisibleNotifier = ValueNotifier<bool>(
    false,
  );

  /// The tabs' names in the log, in nav bar order. Screens opened over the
  /// tabs are logged as over `home`, so the log needs these to say which tab
  /// that was.
  static const List<String> _kTabNames = [
    'Routing',
    'Timetables',
    'Saved trips',
    'Settings',
  ];

  /// Brings the tab at [index] forward, saying in the log why.
  void _showTab(int index, String why, {VoidCallback? alongside}) {
    if (index == _currentIndex && alongside == null) return;
    if (index != _currentIndex) {
      AppLog.info('Navigation', 'tab ${_kTabNames[index]} ($why)');
    }
    setState(() {
      alongside?.call();
      _currentIndex = index;
    });
  }

  void _onNavIndexChanged(int index) => _showTab(index, 'tapped');

  /// Every open screen is closed by now; see [GoToTab.goToTab].
  void _onRequest(TabRequest request) {
    switch (request) {
      case PlanJourney():
        _showTab(
          _kMapTabIndex,
          'a journey was asked for',
          alongside: () => _plan = request,
        );
        if (request.search) {
          unawaited(
            context.start(
              request.task ?? PlanTrip(),
              ItineraryListScreen(params: request.params),
            ),
          );
        }
      case ShowTimetable():
        _showTab(
          _kTimetablesTabIndex,
          'a stop\'s timetable was asked for',
          alongside: () => _timetable = request,
        );
      case ShowTab(:final tab):
        _showTab(tab.index, 'asked for');
      case OpenSettings():
        _showTab(_kSettingsTabIndex, 'settings were asked for');
    }
  }

  /// Index of the map tab, the only one whose sheet can push the nav bar away.
  static const int _kMapTabIndex = 0;
  static const int _kTimetablesTabIndex = 1;
  static const int _kSavedTripsTabIndex = 2;
  static const int _kSettingsTabIndex = 3;

  /// How far the map sheet has to be collapsed before the nav bar starts to
  /// fade, and where it has finished fading. Between the two the bar is on its
  /// way out rather than gone, so a slow drag does not blink it away.
  static const double _kNavFadeStart = 0.6;
  static const double _kNavFadeEnd = 0.9;

  /// How present the floating nav bar should be, given how far the map sheet
  /// is collapsed and whether the map is showing an overlay over everything.
  double _navBarVisibility({
    required double progress,
    required bool overlaysVisible,
  }) {
    if (_currentIndex != _kMapTabIndex) return 1.0;
    if (overlaysVisible) return 0.0;
    if (progress <= _kNavFadeStart) return 1.0;
    if (progress >= _kNavFadeEnd) return 0.0;

    final fadeProgress =
        (progress - _kNavFadeStart) / (_kNavFadeEnd - _kNavFadeStart);
    return 1.0 - Curves.easeInOut.transform(fadeProgress);
  }

  @override
  void dispose() {
    _mapCollapsedNotifier.dispose();
    _mapCollapseProgressNotifier.dispose();
    _overlaysVisibleNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Each tab undoes its own steps first; then back returns to routing.
    return TabHost(
      onRequest: _onRequest,
      child: BackStep(
        canStepBack: _currentIndex != _kMapTabIndex,
        onStepBack: () => _showTab(_kMapTabIndex, 'back'),
        child: Stack(
          children: [
            IndexedStack(
              index: _currentIndex,
              children: [
                MapScreen(
                  onCollapseChanged: (isCollapsed) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      _mapCollapsedNotifier.value = isCollapsed;
                    });
                  },
                  onCollapseProgressChanged: (progress) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      _mapCollapseProgressNotifier.value = progress;
                    });
                  },
                  onOverlayVisibilityChanged: (overlaysVisible) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      _overlaysVisibleNotifier.value = overlaysVisible;
                    });
                  },
                  plan: _plan,
                  isActive: _currentIndex == _kMapTabIndex,
                ),
                TimetablesScreen(
                  initialStop: _timetable?.stop,
                  isOpen: _currentIndex == _kTimetablesTabIndex,
                ),
                SavedTripsScreen(isOpen: _currentIndex == _kSavedTripsTabIndex),
                const SettingsScreen(),
              ],
            ),

            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SafeArea(
                child: ValueListenableBuilder<double>(
                  valueListenable: _mapCollapseProgressNotifier,
                  builder: (context, progress, child) {
                    return ValueListenableBuilder<bool>(
                      valueListenable: _overlaysVisibleNotifier,
                      builder: (context, overlaysVisible, child) {
                        return FloatingNavBar(
                          currentIndex: _currentIndex,
                          onIndexChanged: _onNavIndexChanged,
                          visibility: _navBarVisibility(
                            progress: progress,
                            overlaysVisible: overlaysVisible,
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
