import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../api/motis_request_log.dart';
import '../constants/prefs_keys.dart';
import '../models/results_view.dart';
import '../theme/dark_accent.dart';
import '../utils/app_log.dart';

enum AppThemeMode { light, dark, system }

/// How far the search card's options are open when the card appears. The
/// rider can open or close any of it from there.
enum SearchOptionsOpening {
  /// Each stage as its one-line summary.
  closed,

  /// Each stage open on its quick picks.
  stagesOpen,

  /// Each stage open on every option it has.
  everything,
}

const String _kLog = 'Settings';

class ThemeProvider extends ChangeNotifier with WidgetsBindingObserver {
  static const String _accentColorKey = PrefsKeys.accentColor;
  static const String _mapStyleKey = PrefsKeys.mapStyle;
  static const String _appThemeKey = PrefsKeys.appTheme;
  static const String _vibrationsEnabledKey = PrefsKeys.vibrationsEnabled;
  static const String _searchMapEnabledKey = PrefsKeys.searchMapEnabled;
  static const String _searchOptionsOpeningKey = PrefsKeys.searchOptionsOpening;
  static const String _showCaloriesKey = PrefsKeys.showCalories;
  static const String _showGtfsFieldsKey = PrefsKeys.showGtfsFields;
  static const String _showGraphCopyButtonKey = PrefsKeys.showGraphCopyButton;
  static const String _logMotisRequestsKey = PrefsKeys.logMotisRequests;
  static const String _showNearbyDeparturesKey = PrefsKeys.showNearbyDepartures;
  static const String _defaultResultsViewKey = PrefsKeys.defaultResultsView;

  static const Color defaultAccentColor = Color.fromARGB(255, 0, 113, 133);
  static const String defaultMapStyle = 'default';
  static const AppThemeMode defaultAppThemeMode = AppThemeMode.light;
  static const bool defaultVibrationsEnabled = true;
  static const bool defaultSearchMapEnabled = true;
  static const SearchOptionsOpening defaultSearchOptionsOpening =
      SearchOptionsOpening.closed;
  static const bool defaultShowCalories = false;
  static const bool defaultShowGtfsFields = false;
  static const bool defaultShowGraphCopyButton = false;
  static const bool defaultLogMotisRequests = false;
  static const bool defaultShowNearbyDepartures = true;
  static const ResultsView defaultDefaultResultsView = ResultsView.list;

  static const Color lightBackground = Color(0xFFFFFFFF);

  /// A lifted charcoal rather than near-black, as Android's own dark
  /// settings use: near-black made every colour on it glow.
  static const Color darkBackground = Color(0xFF202124);
  static const Color lightText = Color(0xFF000000);
  static const Color darkText = Color(0xFFE8EAED);

  static ThemeProvider? _instance;

  // TODO: Host remotely
  static const Map<String, String> mapStyleUrls = {
    'default': 'assets/styles/default.json',
    'light': 'assets/styles/light.json',
    'dark': 'assets/styles/dark.json',
  };

  Color _accentColor = defaultAccentColor;
  String _mapStyle = defaultMapStyle;
  AppThemeMode _appThemeMode = defaultAppThemeMode;
  bool _vibrationsEnabled = defaultVibrationsEnabled;
  bool _searchMapEnabled = defaultSearchMapEnabled;
  SearchOptionsOpening _searchOptionsOpening = defaultSearchOptionsOpening;
  bool _showCalories = defaultShowCalories;
  bool _showGtfsFields = defaultShowGtfsFields;
  bool _showGraphCopyButton = defaultShowGraphCopyButton;
  bool _logMotisRequests = defaultLogMotisRequests;
  bool _showNearbyDepartures = defaultShowNearbyDepartures;
  ResultsView _defaultResultsView = defaultDefaultResultsView;
  bool _isInitialized = false;

  static ThemeProvider? get instance => _instance;

  /// The accent as drawn: toned down on the dark theme, as picked otherwise.
  Color get accentColor =>
      isDark ? darkThemeAccent(_accentColor) : _accentColor;

  /// The swatch the rider picked, before the dark theme adapts it.
  Color get pickedAccentColor => _accentColor;
  String get mapStyle => _mapStyle;

  /// Whether the map is drawn dark. Only the dark style is; the default style
  /// is a light map, whatever the app theme.
  bool get isMapDark => _mapStyle == 'dark';
  String get mapStyleUrl =>
      mapStyleUrls[_mapStyle] ?? mapStyleUrls[defaultMapStyle]!;
  AppThemeMode get appThemeMode => _appThemeMode;
  bool get vibrationsEnabled => _vibrationsEnabled;
  SearchOptionsOpening get searchOptionsOpening => _searchOptionsOpening;
  bool get showCalories => _showCalories;
  bool get showGtfsFields => _showGtfsFields;
  bool get showGraphCopyButton => _showGraphCopyButton;
  bool get logMotisRequests => _logMotisRequests;
  bool get showNearbyDepartures => _showNearbyDepartures;

  /// The view search results open on, its tab first.
  ResultsView get defaultResultsView => _defaultResultsView;

  /// The rider's choice, as the appearance toggle shows it.
  bool get searchMapEnabled => _searchMapEnabled;

  /// Whether the search screen may build its map right now.
  ///
  /// False until the stored choice has been read, not just when it is off:
  /// the map starts fetching tiles the moment it is built, so a rider who
  /// turned it off to save data would otherwise pay for one map on every
  /// launch before the setting arrived.
  bool get showsSearchMap => _isInitialized && _searchMapEnabled;
  bool get isInitialized => _isInitialized;

  AppThemeMode get _effectiveAppThemeMode {
    if (_appThemeMode == AppThemeMode.system) {
      final brightness =
          WidgetsBinding.instance.platformDispatcher.platformBrightness;
      return brightness == Brightness.dark
          ? AppThemeMode.dark
          : AppThemeMode.light;
    }
    return _appThemeMode;
  }

  bool get isDark => _effectiveAppThemeMode == AppThemeMode.dark;

  Color get backgroundColor => isDark ? darkBackground : lightBackground;

  Color get textColor => isDark ? darkText : lightText;

  /// Completes once the stored settings are read.
  late final Future<void> loaded;

  ThemeProvider() {
    _instance = this;
    WidgetsBinding.instance.addObserver(this);
    loaded = _loadSettings();
  }

  Future<void> _loadSettings() async {
    // In one go rather than key by key: the app's first frame waits for it.
    final stored = await SharedPreferencesAsync().getAll(
      allowList: const {
        _accentColorKey,
        _mapStyleKey,
        _appThemeKey,
        _vibrationsEnabledKey,
        _searchMapEnabledKey,
        _searchOptionsOpeningKey,
        _showCaloriesKey,
        _showGtfsFieldsKey,
        _showGraphCopyButtonKey,
        _logMotisRequestsKey,
        _showNearbyDeparturesKey,
        _defaultResultsViewKey,
      },
    );
    bool flag(String key, {required bool orElse}) =>
        stored[key] as bool? ?? orElse;

    final colorValue = stored[_accentColorKey] as int?;
    if (colorValue != null) {
      _accentColor = Color(colorValue);
    }

    _mapStyle = stored[_mapStyleKey] as String? ?? defaultMapStyle;

    final savedTheme = stored[_appThemeKey] as String?;
    if (savedTheme != null) {
      _appThemeMode = AppThemeMode.values.firstWhere(
        (mode) => mode.name == savedTheme,
        orElse: () => defaultAppThemeMode,
      );
    }

    _vibrationsEnabled = flag(
      _vibrationsEnabledKey,
      orElse: defaultVibrationsEnabled,
    );
    _searchMapEnabled = flag(
      _searchMapEnabledKey,
      orElse: defaultSearchMapEnabled,
    );

    final savedOpening = stored[_searchOptionsOpeningKey] as String?;
    _searchOptionsOpening = SearchOptionsOpening.values.firstWhere(
      (opening) => opening.name == savedOpening,
      orElse: () => defaultSearchOptionsOpening,
    );

    _showCalories = flag(_showCaloriesKey, orElse: defaultShowCalories);
    _showGtfsFields = flag(_showGtfsFieldsKey, orElse: defaultShowGtfsFields);
    _showGraphCopyButton = flag(
      _showGraphCopyButtonKey,
      orElse: defaultShowGraphCopyButton,
    );

    _logMotisRequests = flag(
      _logMotisRequestsKey,
      orElse: defaultLogMotisRequests,
    );
    MotisRequestLog.enabled = _logMotisRequests;

    _showNearbyDepartures = flag(
      _showNearbyDeparturesKey,
      orElse: defaultShowNearbyDepartures,
    );

    final savedResultsView = stored[_defaultResultsViewKey] as String?;
    _defaultResultsView = ResultsView.values.firstWhere(
      (view) => view.name == savedResultsView,
      orElse: () => defaultDefaultResultsView,
    );

    _isInitialized = true;
    AppLog.debug(
      _kLog,
      'Loaded: theme ${_appThemeMode.name}, map $_mapStyle, '
      'vibrations $_vibrationsEnabled, search map $_searchMapEnabled, '
      'nearby departures $_showNearbyDepartures, '
      'results view ${_defaultResultsView.name}, '
      'request log $_logMotisRequests',
    );
    notifyListeners();
  }

  /// A setting as the rider changed it: its key and value, never more.
  /// Every value here is a switch, a colour or a choice from a list.
  static void _logSetting(String key, Object value) =>
      AppLog.info(_kLog, '$key = $value');

  Future<void> setAccentColor(Color color) async {
    if (_accentColor == color) return;

    _accentColor = color;
    notifyListeners();

    final prefs = SharedPreferencesAsync();
    _logSetting(_accentColorKey, color.toARGB32());
    await prefs.setInt(_accentColorKey, color.toARGB32());
  }

  Future<void> resetAccentColor() async {
    if (_accentColor == defaultAccentColor) return;

    _accentColor = defaultAccentColor;
    notifyListeners();

    final prefs = SharedPreferencesAsync();
    _logSetting(_accentColorKey, 'default');
    await prefs.remove(_accentColorKey);
  }

  Future<void> setMapStyle(String style) async {
    if (_mapStyle == style) return;
    if (!mapStyleUrls.containsKey(style)) return;

    _mapStyle = style;
    notifyListeners();

    final prefs = SharedPreferencesAsync();
    _logSetting(_mapStyleKey, style);
    await prefs.setString(_mapStyleKey, style);
  }

  Future<void> setAppThemeMode(AppThemeMode mode) async {
    if (_appThemeMode == mode) return;

    _appThemeMode = mode;
    notifyListeners();

    final prefs = SharedPreferencesAsync();
    _logSetting(_appThemeKey, mode.name);
    await prefs.setString(_appThemeKey, mode.name);
  }

  Future<void> setVibrationsEnabled(bool enabled) async {
    if (_vibrationsEnabled == enabled) return;

    _vibrationsEnabled = enabled;
    notifyListeners();

    final prefs = SharedPreferencesAsync();
    _logSetting(_vibrationsEnabledKey, enabled);
    await prefs.setBool(_vibrationsEnabledKey, enabled);
  }

  Future<void> setSearchMapEnabled(bool enabled) async {
    if (_searchMapEnabled == enabled) return;

    _searchMapEnabled = enabled;
    notifyListeners();

    final prefs = SharedPreferencesAsync();
    _logSetting(_searchMapEnabledKey, enabled);
    await prefs.setBool(_searchMapEnabledKey, enabled);
  }

  Future<void> setSearchOptionsOpening(SearchOptionsOpening opening) async {
    if (_searchOptionsOpening == opening) return;

    _searchOptionsOpening = opening;
    notifyListeners();

    final prefs = SharedPreferencesAsync();
    _logSetting(_searchOptionsOpeningKey, opening.name);
    await prefs.setString(_searchOptionsOpeningKey, opening.name);
  }

  Future<void> setShowCalories(bool show) async {
    if (_showCalories == show) return;

    _showCalories = show;
    notifyListeners();

    final prefs = SharedPreferencesAsync();
    _logSetting(_showCaloriesKey, show);
    await prefs.setBool(_showCaloriesKey, show);
  }

  Future<void> setShowGtfsFields(bool show) async {
    if (_showGtfsFields == show) return;

    _showGtfsFields = show;
    notifyListeners();

    final prefs = SharedPreferencesAsync();
    _logSetting(_showGtfsFieldsKey, show);
    await prefs.setBool(_showGtfsFieldsKey, show);
  }

  Future<void> setShowGraphCopyButton(bool show) async {
    if (_showGraphCopyButton == show) return;

    _showGraphCopyButton = show;
    notifyListeners();

    final prefs = SharedPreferencesAsync();
    _logSetting(_showGraphCopyButtonKey, show);
    await prefs.setBool(_showGraphCopyButtonKey, show);
  }

  Future<void> setLogMotisRequests(bool log) async {
    if (_logMotisRequests == log) return;

    _logMotisRequests = log;
    MotisRequestLog.enabled = log;
    notifyListeners();

    final prefs = SharedPreferencesAsync();
    _logSetting(_logMotisRequestsKey, log);
    await prefs.setBool(_logMotisRequestsKey, log);
  }

  Future<void> setShowNearbyDepartures(bool show) async {
    if (_showNearbyDepartures == show) return;

    _showNearbyDepartures = show;
    notifyListeners();

    final prefs = SharedPreferencesAsync();
    _logSetting(_showNearbyDeparturesKey, show);
    await prefs.setBool(_showNearbyDeparturesKey, show);
  }

  Future<void> setDefaultResultsView(ResultsView view) async {
    if (_defaultResultsView == view) return;

    _defaultResultsView = view;
    notifyListeners();

    final prefs = SharedPreferencesAsync();
    _logSetting(_defaultResultsViewKey, view.name);
    await prefs.setString(_defaultResultsViewKey, view.name);
  }

  @override
  void didChangePlatformBrightness() {
    if (_appThemeMode == AppThemeMode.system) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_instance == this) {
      _instance = null;
    }
    super.dispose();
  }
}
