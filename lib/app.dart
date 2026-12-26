import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:oktoast/oktoast.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'environment.dart';
import 'constants/prefs_keys.dart';
import 'models/my_location.dart';
import 'models/routing_params.dart';
import 'models/time_selection.dart';
import 'navigation/navigation_log.dart';
import 'navigation/routes.dart';
import 'providers/backend_provider.dart';
import 'providers/theme_provider.dart';
import 'providers/trip_task.dart';
import 'screens/itinerary_list_screen.dart';
import 'screens/main_navigation_screen.dart';
import 'screens/shared_trip_screen.dart';
import 'screens/welcome_screen.dart';
import 'services/backend_reload_service.dart';
import 'services/saved_trips_service.dart';
import 'services/start_screen_service.dart';
import 'services/transitous_geocode_service.dart';
import 'theme/readable_text_scaler.dart';
import 'test_links/test_link.dart';
import 'test_links/test_link_runner.dart';
import 'test_links/test_status.dart';
import 'theme/system_bars.dart';
import 'utils/trip_link.dart';
import 'widgets/offline_banner_shell.dart';
import 'utils/app_log.dart';
import 'theme/text_formats.dart';

/// One list for the life of the app: the theme rebuilds [WidgetsApp], and
/// a new observer each time would be detached and attached again.
final List<NavigatorObserver> _navigatorObservers = [
  NavigationLog(),
  if (kTestLinksEnabled) TestStatus.appRoutes,
];

class Transportia extends StatelessWidget {
  const Transportia({super.key, required this.backend});

  /// Built in `main()`, with the stored settings already read.
  final BackendProvider backend;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) {
            final theme = ThemeProvider();
            StartScreenService.begin(theme);
            return theme;
          },
        ),
        ChangeNotifierProvider(
          create: (_) {
            BackendReloadService.watch(backend);
            return backend;
          },
        ),
      ],
      child: OKToast(
        child: Consumer<ThemeProvider>(
          builder: (context, themeProvider, _) {
            final baseTextStyle = TextFormats.body.copyWith(
              color: themeProvider.textColor,
            );
            return WidgetsApp(
              title: Environment.appName,
              color: themeProvider.backgroundColor,
              debugShowCheckedModeBanner: false,
              localizationsDelegates: const [
                DefaultWidgetsLocalizations.delegate,
                DefaultCupertinoLocalizations.delegate,
              ],
              supportedLocales: const [Locale('en', 'US'), Locale('en')],
              navigatorObservers: _navigatorObservers,
              pageRouteBuilder:
                  <T>(RouteSettings settings, WidgetBuilder builder) =>
                      ScreenRoute<T>(settings: settings, builder: builder),
              textStyle: baseTextStyle,
              builder: (context, child) {
                final content = child ?? const SizedBox.shrink();
                // Above every route, so each screen gets bars that match the
                // theme without having to ask for them.
                return AnnotatedRegion<SystemUiOverlayStyle>(
                  value: systemBarsFor(isDark: themeProvider.isDark),
                  child: ColoredBox(
                    color: themeProvider.backgroundColor,
                    // Cupertino widgets (sheets, dialogs, text fields)
                    // otherwise follow the phone's dark mode, not the app's:
                    // a light app on a dark phone got dark sheets.
                    child: CupertinoTheme(
                      data: CupertinoThemeData(
                        brightness: themeProvider.isDark
                            ? Brightness.dark
                            : Brightness.light,
                      ),
                      // Inside the CupertinoTheme, not around it: that theme
                      // sets its own IconTheme to its primary colour, iOS
                      // blue, which would otherwise colour every icon that
                      // names no colour of its own.
                      child: IconTheme(
                        data: IconThemeData(color: themeProvider.textColor),
                        child: ReadableTextScale(
                          child: OfflineBannerShell(child: content),
                        ),
                      ),
                    ),
                  ),
                );
              },
              home: const _RootGate(),
            );
          },
        ),
      ),
    );
  }
}

class _RootGate extends StatefulWidget {
  const _RootGate();

  @override
  State<_RootGate> createState() => _RootGateState();
}

class _RootGateState extends State<_RootGate> {
  static const _kWelcomeSeenKey = PrefsKeys.welcomeSeen;
  static const _kLog = 'AppLinks';
  bool? _seen;
  StreamSubscription<Uri>? _appLinkSubscription;
  late final AppLifecycleListener _lifecycle;

  /// Coming and going at info, the states between them at debug: a log
  /// should show when the rider left the app and came back.
  static void _logLifecycle(AppLifecycleState state) {
    final line = 'App ${state.name}';
    switch (state) {
      case AppLifecycleState.resumed ||
          AppLifecycleState.paused ||
          AppLifecycleState.detached:
        AppLog.info('Lifecycle', line);
      case AppLifecycleState.inactive || AppLifecycleState.hidden:
        AppLog.debug('Lifecycle', line);
    }
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onStateChange: _logLifecycle);
    // After the welcome flag is read: a link that opens the app has to know
    // whether there are tabs to land on.
    unawaited(
      _init().then((_) {
        if (mounted) return _initDeepLinks();
      }),
    );
  }

  Future<void> _initDeepLinks() async {
    try {
      final appLinks = AppLinks();

      // Hands over the link that opened the app as well; asking for that one
      // apart would open it twice.
      _appLinkSubscription = appLinks.uriLinkStream.listen(
        _handleIncomingDeepLink,
        onError: (Object error, StackTrace stackTrace) {
          AppLog.error(
            _kLog,
            'Failed to process incoming app link',
            error: error,
            stackTrace: stackTrace,
          );
        },
      );
    } catch (error, stackTrace) {
      AppLog.error(
        _kLog,
        'Unable to initialize deep link handling',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _init() async {
    final theme = context.read<ThemeProvider>();
    // Whatever is painted first takes the start screen away, so that has to be
    // the app.
    final binding = WidgetsBinding.instance..deferFirstFrame();
    try {
      final prefs = SharedPreferencesAsync();
      final seen = await prefs.getBool(_kWelcomeSeenKey) ?? false;
      // Read alongside, so the first screen is in the rider's theme at once.
      await theme.loaded;
      if (!mounted) return;
      AppLog.info(
        'Lifecycle',
        seen ? 'Opening the main screen' : 'Opening the welcome flow',
      );
      setState(() => _seen = seen);
    } finally {
      // Laid out once unseen: the search only knows its place after that.
      await binding.endOfFrame;
      binding.allowFirstFrame();
      await binding.endOfFrame;
      unawaited(
        // Can wait, so it waits: the start screen only goes while the app is
        // idle.
        StartScreenService.appIsUp().then(
          (_) => SavedTripsService.tidyCalendar(),
        ),
      );
    }
  }

  void _handleWelcomeFinished() {
    if (!mounted) return;
    AppLog.info('Lifecycle', 'Welcome finished; opening the main screen');
    setState(() => _seen = true);
  }

  void _handleIncomingDeepLink(Uri uri) {
    if (kTestLinksEnabled && uri.scheme == kTestLinkScheme) {
      unawaited(TestLinkRunner.run(context, uri, hasTabs: _seen ?? false));
      return;
    }
    if (uri.scheme == 'geo') {
      _handleGeoLink(uri);
      return;
    }
    final link = TripLink.tryParse(uri);
    if (link == null) {
      // Scheme and host only: the rest of a link can hold a place.
      AppLog.warning(
        _kLog,
        'Ignoring a link the app cannot read (${uri.scheme}://${uri.host})',
      );
      return;
    }
    AppLog.info(_kLog, 'Trip link: opening the shared trip');
    context.open(SharedTripScreen(link: link));
  }

  void _handleGeoLink(Uri uri) {
    final destination = _parseGeoUri(uri);
    // Never the link itself: it is a place.
    if (destination == null) {
      AppLog.warning(_kLog, 'Ignoring a geo link without coordinates');
      return;
    }

    final params = RoutingParams(
      from: myLocationSuggestion,
      to: TransitousLocationSuggestion.fromLatLon(destination),
      time: TimeSelection.now(),
    );
    if (_seen != true) {
      AppLog.info(_kLog, 'Geo link: routes from here, without the tabs');
      // No routing screen behind the welcome flow to land on.
      context.start(PlanTrip(), ItineraryListScreen(params: params));
      return;
    }
    AppLog.info(_kLog, 'Geo link: routes from here, over the routing tab');
    unawaited(ItineraryListScreen.searchOverRouting(context, params));
  }

  /// Parses `geo:lat,lon` and `geo:0,0?q=lat,lon(label)` URIs, the two
  /// forms produced by Android/iOS when a `geo:` link is shared or tapped.
  LatLng? _parseGeoUri(Uri uri) {
    final direct = TransitousGeocodeService.tryParseLatLon(uri.path);
    if (direct != null && (direct.latitude != 0 || direct.longitude != 0)) {
      return direct;
    }

    final query = uri.queryParameters['q'];
    if (query != null) {
      final match = RegExp(
        r'^\s*(-?\d{1,3}(?:\.\d+)?)\s*,\s*(-?\d{1,3}(?:\.\d+)?)',
      ).firstMatch(query);
      if (match != null) {
        final lat = double.tryParse(match.group(1)!);
        final lon = double.tryParse(match.group(2)!);
        if (lat != null && lon != null) {
          return LatLng(lat, lon);
        }
      }
    }

    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (_seen == null) {
      return const SizedBox.expand();
    }
    final mainChild = _seen!
        ? const MainNavigationScreen()
        : WelcomeScreen(onFinished: _handleWelcomeFinished);

    return mainChild;
  }

  @override
  void dispose() {
    _appLinkSubscription?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }
}
