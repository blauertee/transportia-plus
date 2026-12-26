import '../navigation/routes.dart';
import '../navigation/tabs.dart';
import '../screens/advanced_settings_screen.dart';
import '../screens/app_logs_screen.dart';
import '../screens/appearance_screen.dart';
import '../screens/backup_screen.dart';
import '../screens/calendar_settings_screen.dart';
import '../screens/developer_info_screen.dart';
import '../screens/geo_data_screen.dart';
import '../screens/info_screen.dart';
import '../screens/legal_screen.dart';
import '../screens/location_settings_screen.dart';
import '../screens/logo_game_screen.dart';
import '../screens/quick_access_screen.dart';
import '../screens/request_log_screen.dart';
import '../screens/search_options_screen.dart';

/// The screens under a tab that need nothing to open, by their path: each
/// with the ones it is reached through, so back goes the usual way.
///
/// `test/test_links/test_screens_test.dart` fails on a screen no link opens.
const Map<String, ({TabRequest tab, List<Screen<Never>> screens})>
kTestScreens = {
  'routing': (tab: ShowTab(AppTab.routing), screens: []),
  'timetables': (tab: ShowTab(AppTab.timetables), screens: []),
  'trips': (tab: ShowTab(AppTab.trips), screens: []),
  'settings': (tab: ShowTab(AppTab.settings), screens: []),
  'settings/location': (
    tab: ShowTab(AppTab.settings),
    screens: [LocationSettingsScreen()],
  ),
  'settings/appearance': (
    tab: ShowTab(AppTab.settings),
    screens: [AppearanceScreen()],
  ),
  'settings/search-options': (
    tab: ShowTab(AppTab.settings),
    screens: [SearchOptionsScreen()],
  ),
  'settings/search-options/quick-access': (
    tab: ShowTab(AppTab.settings),
    screens: [SearchOptionsScreen(), QuickAccessScreen()],
  ),
  'settings/advanced': (
    tab: ShowTab(AppTab.settings),
    screens: [AdvancedSettingsScreen()],
  ),
  'settings/advanced/request-log': (
    tab: ShowTab(AppTab.settings),
    screens: [AdvancedSettingsScreen(), RequestLogScreen()],
  ),
  'settings/advanced/logs': (
    tab: ShowTab(AppTab.settings),
    screens: [AdvancedSettingsScreen(), AppLogsScreen()],
  ),
  'settings/calendar': (
    tab: ShowTab(AppTab.settings),
    screens: [CalendarSettingsScreen()],
  ),
  'settings/geo-data': (
    tab: ShowTab(AppTab.settings),
    screens: [GeoDataScreen()],
  ),
  'settings/backup': (tab: ShowTab(AppTab.settings), screens: [BackupScreen()]),
  'settings/about': (tab: ShowTab(AppTab.settings), screens: [InfoScreen()]),
  'settings/legal': (tab: ShowTab(AppTab.settings), screens: [LegalScreen()]),
  'settings/developer': (
    tab: ShowTab(AppTab.settings),
    screens: [DeveloperInfoScreen()],
  ),
  'settings/logo-game': (
    tab: ShowTab(AppTab.settings),
    screens: [LogoGameScreen()],
  ),
};
