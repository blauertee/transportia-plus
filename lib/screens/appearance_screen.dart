import 'package:transportia/widgets/pressable_highlight.dart';
import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../models/results_view.dart';
import '../navigation/routes.dart';
import '../providers/theme_provider.dart';
import '../theme/dark_accent.dart';
import '../theme/app_colors.dart';
import '../widgets/app_screen.dart';
import '../widgets/choice_sheet.dart';
import '../widgets/options/choice_card.dart';
import '../widgets/settings_card.dart';
import '../widgets/section_title.dart';
import '../widgets/toggle_card.dart';
import '../theme/app_text.dart';
import '../theme/text_formats.dart';

class AppearanceScreen extends StatefulWidget with Screen<Never> {
  const AppearanceScreen({super.key});

  @override
  State<AppearanceScreen> createState() => _AppearanceScreenState();
}

class _AppearanceScreenState extends State<AppearanceScreen> {
  final List<Color> _accentColors = [
    const Color.fromARGB(255, 0, 113, 133),
    const Color(0xFF007AFF),
    const Color(0xFF34C759),
    const Color(0xFFFF9500),
    const Color(0xFFFF3B30),
    const Color(0xFFAF52DE),
    const Color(0xFFFF2D55),
    const Color(0xFF5856D6),
  ];

  Future<void> _saveAccentColor(Color color) async {
    final themeProvider = context.read<ThemeProvider>();
    await themeProvider.setAccentColor(color);
  }

  Future<void> _resetToDefault() async {
    final themeProvider = context.read<ThemeProvider>();
    await themeProvider.resetAccentColor();
  }

  Future<void> _saveMapStyle(String style) async {
    final themeProvider = context.read<ThemeProvider>();
    await themeProvider.setMapStyle(style);
  }

  Future<void> _saveAppThemeMode(AppThemeMode mode) async {
    final themeProvider = context.read<ThemeProvider>();
    await themeProvider.setAppThemeMode(mode);
  }

  Future<void> _saveVibrationsEnabled(bool enabled) async {
    final themeProvider = context.read<ThemeProvider>();
    await themeProvider.setVibrationsEnabled(enabled);
  }

  Future<void> _saveSearchMapEnabled(bool enabled) async {
    final themeProvider = context.read<ThemeProvider>();
    await themeProvider.setSearchMapEnabled(enabled);
  }

  Future<void> _saveSearchOptionsOpening(SearchOptionsOpening opening) async {
    final themeProvider = context.read<ThemeProvider>();
    await themeProvider.setSearchOptionsOpening(opening);
  }

  Future<void> _saveDefaultResultsView(ResultsView view) async {
    final themeProvider = context.read<ThemeProvider>();
    await themeProvider.setDefaultResultsView(view);
  }

  Future<void> _saveShowCalories(bool show) async {
    final themeProvider = context.read<ThemeProvider>();
    await themeProvider.setShowCalories(show);
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = context.watch<ThemeProvider>();
    final selectedAccentColor = themeProvider.accentColor;
    final selectedAppThemeMode = themeProvider.appThemeMode;
    final vibrationsEnabled = themeProvider.vibrationsEnabled;
    final searchMapEnabled = themeProvider.searchMapEnabled;
    final searchOptionsOpening = themeProvider.searchOptionsOpening;
    final showCalories = themeProvider.showCalories;
    final defaultResultsView = themeProvider.defaultResultsView;

    return AppScreen.page(
      icon: LucideIcons.palette,
      title: 'Appearance',
      subtitle: 'Personalise the look and feel of the app',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Expanded(child: SectionTitle(text: 'Accent colour')),
              if (themeProvider.pickedAccentColor !=
                  ThemeProvider.defaultAccentColor)
                PressableHighlight(
                  onPressed: _resetToDefault,
                  enableHaptics: false,
                  child: Text(
                    'Reset',
                    style: TextFormats.subheadline.copyWith(
                      color: selectedAccentColor,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          SettingsCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final color in _accentColors)
                    _AccentSwatch(
                      color: themeProvider.isDark
                          ? darkThemeAccent(color)
                          : color,
                      isPicked: themeProvider.pickedAccentColor == color,
                      onTap: () => _saveAccentColor(color),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 32),
          const SectionTitle(text: 'Theme and map'),
          const SizedBox(height: 16),
          ChoiceCard(
            icon: LucideIcons.sunMoon,
            title: 'App theme',
            choices: const [
              ChoiceOption(
                value: AppThemeMode.light,
                label: 'Light',
                icon: LucideIcons.sun,
                subtitle: 'Dark text on white, whatever the phone is set to',
              ),
              ChoiceOption(
                value: AppThemeMode.dark,
                label: 'Dark',
                icon: LucideIcons.moon,
                subtitle:
                    'Light text on charcoal, whatever the phone is set to',
              ),
              ChoiceOption(
                value: AppThemeMode.system,
                label: 'System',
                icon: LucideIcons.smartphone,
                subtitle: 'Light or dark as the phone is, switching with it',
              ),
            ],
            selected: selectedAppThemeMode,
            onChanged: _saveAppThemeMode,
          ),
          const SizedBox(height: 12),
          ChoiceCard(
            icon: LucideIcons.map,
            title: 'Map style',
            choices: const [
              ChoiceOption(
                value: 'default',
                label: 'Default',
                icon: LucideIcons.map,
                subtitle: 'A light map in colour, with parks and water',
              ),
              ChoiceOption(
                value: 'light',
                label: 'Light',
                icon: LucideIcons.sun,
                subtitle: 'A pale grey map',
              ),
              ChoiceOption(
                value: 'dark',
                label: 'Dark',
                icon: LucideIcons.moon,
                subtitle: 'A near-black map',
              ),
            ],
            selected: themeProvider.mapStyle,
            onChanged: _saveMapStyle,
          ),
          const SizedBox(height: 12),
          ToggleCard(
            icon: searchMapEnabled ? LucideIcons.map : LucideIcons.mapMinus,
            title: 'Map on the search screen',
            subtitle: searchMapEnabled
                ? 'Shown above the search, with live vehicles'
                : 'Hidden, so no map data is downloaded until you '
                      'open a map yourself',
            value: searchMapEnabled,
            onChanged: _saveSearchMapEnabled,
          ),
          const SizedBox(height: 32),
          const SectionTitle(text: 'Search'),
          const SizedBox(height: 16),
          ChoiceCard(
            icon: LucideIcons.slidersHorizontal,
            title: 'Search options open',
            choices: const [
              ChoiceOption(
                value: SearchOptionsOpening.closed,
                label: 'Summaries',
                icon: LucideIcons.chevronsDownUp,
                subtitle:
                    'Each part of the trip is one line. Tap it to see its '
                    'options.',
              ),
              ChoiceOption(
                value: SearchOptionsOpening.stagesOpen,
                label: 'Quick icons',
                icon: LucideIcons.layoutGrid,
                subtitle: 'Each part of the trip shows its row of icons.',
              ),
              ChoiceOption(
                value: SearchOptionsOpening.everything,
                label: 'All options',
                icon: LucideIcons.slidersHorizontal,
                subtitle:
                    'Each part of the trip shows every option, sliders '
                    'included.',
              ),
            ],
            selected: searchOptionsOpening,
            onChanged: _saveSearchOptionsOpening,
          ),
          const SizedBox(height: 12),
          ChoiceCard(
            icon: LucideIcons.listTree,
            title: 'Results open on',
            choices: const [
              ChoiceOption(
                value: ResultsView.list,
                label: 'List',
                icon: LucideIcons.list,
                subtitle:
                    'One journey under the other. The Mesh is one tap '
                    'away.',
              ),
              ChoiceOption(
                value: ResultsView.graph,
                label: 'Mesh',
                icon: LucideIcons.route,
                subtitle:
                    'Every journey drawn together. The list is one tap '
                    'away.',
              ),
            ],
            selected: defaultResultsView,
            onChanged: _saveDefaultResultsView,
          ),
          const SizedBox(height: 32),
          const SectionTitle(text: 'Trips'),
          const SizedBox(height: 8),
          Text(
            'Choose what a trip tells you besides the way',
            style: AppText.bodyFaint,
          ),
          const SizedBox(height: 16),
          ToggleCard(
            icon: LucideIcons.flame,
            title: 'Show calories',
            subtitle: showCalories
                ? 'An estimate for the walking on each trip'
                : 'Hidden on trip lists and trip details',
            value: showCalories,
            onChanged: _saveShowCalories,
          ),
          const SizedBox(height: 32),
          const SectionTitle(text: 'Interaction'),
          const SizedBox(height: 8),
          Text(
            'Choose whether the app should use tactile feedback',
            style: AppText.bodyFaint,
          ),
          const SizedBox(height: 16),
          ToggleCard(
            icon: vibrationsEnabled
                ? LucideIcons.vibrate
                : LucideIcons.vibrateOff,
            title: 'App vibrations',
            subtitle: vibrationsEnabled
                ? 'Haptic feedback is enabled throughout the app'
                : 'Haptic feedback is disabled throughout the app',
            value: vibrationsEnabled,
            onChanged: _saveVibrationsEnabled,
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}

/// One accent colour to pick, ticked when it is the one in use.
class _AccentSwatch extends StatelessWidget {
  const _AccentSwatch({
    required this.color,
    required this.isPicked,
    required this.onTap,
  });

  final Color color;
  final bool isPicked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: isPicked,
      label: 'Accent colour',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          width: 34,
          height: 34,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          child: isPicked
              ? Icon(LucideIcons.check, color: AppColors.onFill, size: 18)
              : null,
        ),
      ),
    );
  }
}
