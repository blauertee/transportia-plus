import 'dart:async';

import 'package:transportia/screens/advanced_settings_screen.dart';
import 'package:transportia/screens/appearance_screen.dart';
import 'package:transportia/screens/backup_screen.dart';
import 'package:transportia/screens/calendar_settings_screen.dart';
import 'package:transportia/services/calendar_service.dart';
import 'package:transportia/screens/developer_info_screen.dart';
import 'package:transportia/screens/geo_data_screen.dart';
import 'package:transportia/screens/info_screen.dart';
import 'package:transportia/screens/legal_screen.dart';
import 'package:transportia/screens/logo_game_screen.dart';
import 'package:transportia/screens/location_settings_screen.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/screens/search_options_screen.dart';
import 'package:transportia/environment.dart';
import 'package:flutter/cupertino.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../providers/theme_provider.dart';
import '../widgets/app_logo.dart';
import '../widgets/settings_section.dart';
import '../utils/app_version.dart';
import '../widgets/settings_tile.dart';
import '../widgets/app_screen.dart';
import '../theme/app_text.dart';

/// How long the version line has to be held to open the developer screen.
/// Long enough that nobody reaches it by resting a thumb there.
const Duration _kDebugUnlockHold = Duration(seconds: 5);

/// How many taps on the logo in a row open the game behind it, and how long
/// the next one may take.
const int _kGameTaps = 5;
const Duration _kGameTapGap = Duration(seconds: 1);

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Timer? _debugHoldTimer;
  bool _debugOpened = false;
  Timer? _gameTapTimer;
  int _gameTaps = 0;

  @override
  void dispose() {
    _debugHoldTimer?.cancel();
    _gameTapTimer?.cancel();
    super.dispose();
  }

  void _startDebugHold() {
    _debugHoldTimer?.cancel();
    _debugOpened = false;
    _debugHoldTimer = Timer(_kDebugUnlockHold, _openDeveloperInfo);
  }

  void _cancelDebugHold() {
    _debugHoldTimer?.cancel();
    _debugHoldTimer = null;
  }

  void _openDeveloperInfo() {
    if (!mounted || _debugOpened) return;
    _debugOpened = true;
    context.open(const DeveloperInfoScreen());
  }

  void _countGameTap() {
    _cancelDebugHold();
    _gameTapTimer?.cancel();
    if (_debugOpened) return;
    _gameTaps++;
    if (_gameTaps == _kGameTaps) {
      _gameTaps = 0;
      context.open(const LogoGameScreen());
      return;
    }
    _gameTapTimer = Timer(_kGameTapGap, () => _gameTaps = 0);
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    return AppScreen.tab(
      icon: LucideIcons.settings,
      title: 'Settings',
      subtitle: 'Preferences and information',
      // The sections carry their own side padding.
      padding: const EdgeInsets.only(top: 4),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsSection(
            title: 'Preferences',
            children: [
              SettingsTile(
                icon: LucideIcons.mapPin,
                title: 'Location',
                subtitle: 'Location permissions',
                onPressed: () {
                  context.open(const LocationSettingsScreen());
                },
              ),
              SettingsTile(
                icon: LucideIcons.palette,
                title: 'Appearance',
                subtitle: 'Theme and display',
                onPressed: () {
                  context.open(const AppearanceScreen());
                },
              ),
              SettingsTile(
                icon: LucideIcons.settings2,
                title: 'Search and routing options',
                subtitle: 'Place search, rental providers, transfers',
                onPressed: () {
                  context.open(const SearchOptionsScreen());
                },
              ),
              SettingsTile(
                icon: LucideIcons.terminal,
                title: 'Advanced',
                subtitle: 'Technical details for debugging',
                onPressed: () {
                  context.open(const AdvancedSettingsScreen());
                },
              ),
            ],
          ),

          const SizedBox(height: 12),

          SettingsSection(
            title: 'Synchronisation',
            children: [
              if (CalendarService.isSupported)
                SettingsTile(
                  icon: LucideIcons.calendarSync,
                  title: CalendarSettingsScreen.title,
                  subtitle: 'Add saved trips to your calendar',
                  onPressed: () {
                    context.open(const CalendarSettingsScreen());
                  },
                ),
              SettingsTile(
                icon: LucideIcons.mapPinned,
                title: GeoDataScreen.title,
                subtitle: 'Saved places to and from map files',
                onPressed: () {
                  context.open(const GeoDataScreen());
                },
              ),
              SettingsTile(
                icon: LucideIcons.databaseBackup,
                title: BackupScreen.title,
                subtitle: 'Everything the app keeps, in one file',
                onPressed: () {
                  context.open(const BackupScreen());
                },
              ),
            ],
          ),

          const SizedBox(height: 12),

          SettingsSection(
            title: 'About',
            children: [
              SettingsTile(
                icon: LucideIcons.info,
                title: 'About ${Environment.appName}',
                subtitle: 'About, credits, and more',
                onPressed: () {
                  context.open(const InfoScreen());
                },
              ),
              SettingsTile(
                icon: LucideIcons.scale,
                title: 'Legal',
                subtitle: 'Privacy policy and terms of service',
                onPressed: () {
                  context.open(const LegalScreen());
                },
              ),
            ],
          ),

          const SizedBox(height: 32),

          Center(
            child: Column(
              children: [
                GestureDetector(
                  onTapDown: (_) => _startDebugHold(),
                  onTapUp: (_) => _countGameTap(),
                  onTapCancel: _cancelDebugHold,
                  child: const AppLogo(size: 56),
                ),
                const SizedBox(height: 12),
                Text(Environment.appName, style: AppText.heading),
                const SizedBox(height: 4),
                Text('Version ${AppVersion.current}', style: AppText.subtitle),
                const SizedBox(height: 4),
                Text(
                  'Created by Wafler.one, plussed by blauertee',
                  style: AppText.caption,
                ),
                const SizedBox(height: 112),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
