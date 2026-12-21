import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../models/geo_file_format.dart';
import '../navigation/routes.dart';
import '../providers/theme_provider.dart';
import '../services/favorites_service.dart';
import '../theme/app_text.dart';
import '../widgets/app_screen.dart';
import '../widgets/choice_sheet.dart';
import '../widgets/rule_line.dart';
import '../widgets/section_title.dart';
import '../widgets/settings_card.dart';
import '../widgets/settings_tile.dart';
import '../widgets/validation_toast.dart';

IconData _iconOf(GeoFileFormat format) => switch (format) {
  GeoFileFormat.kmz => LucideIcons.fileArchive,
  GeoFileFormat.kml => LucideIcons.fileCode,
  GeoFileFormat.gpx => LucideIcons.navigation,
  GeoFileFormat.geoJson => LucideIcons.braces,
};

/// Where the rider takes their saved places to other map apps as a file,
/// and brings pins from one in.
class GeoDataScreen extends StatefulWidget with Screen<Never> {
  const GeoDataScreen({super.key});

  /// The screen's title, and the label of the settings tile that opens it.
  static const String title = 'Geo data';

  @override
  State<GeoDataScreen> createState() => _GeoDataScreenState();
}

class _GeoDataScreenState extends State<GeoDataScreen> {
  @override
  void initState() {
    super.initState();
    unawaited(FavoritesService.getFavorites());
  }

  Future<void> _export() async {
    final format = await context.open(
      ChoiceSheet(
        title: 'Export as',
        selected: GeoFileFormat.kmz,
        options: [
          for (final format in GeoFileFormat.values)
            ChoiceOption(
              value: format,
              label: format.label,
              icon: _iconOf(format),
              subtitle: format.apps,
            ),
        ],
      ),
    );
    if (format == null || !mounted) return;
    // TODO(#138): write the file and hand it to the share sheet.
    showValidationToast(context, 'Export is not ready yet');
  }

  void _import() {
    // TODO(#138): pick a file, read its pins, open ImportPlacesScreen.
    showValidationToast(context, 'Import is not ready yet');
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: FavoritesService.favoritesListenable,
      builder: (context, places, _) => GeoDataView(
        placeCount: places.length,
        onExport: () => unawaited(_export()),
        onImport: _import,
      ),
    );
  }
}

/// The geo data page as it stands, with what each action does passed in.
class GeoDataView extends StatelessWidget {
  const GeoDataView({
    super.key,
    required this.placeCount,
    required this.onExport,
    required this.onImport,
  });

  final int placeCount;
  final VoidCallback onExport;
  final VoidCallback onImport;

  bool get _hasPlaces => placeCount > 0;

  String get _places => placeCount == 1 ? '1 place' : '$placeCount places';

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    return AppScreen.page(
      icon: LucideIcons.mapPinned,
      title: GeoDataScreen.title,
      subtitle: _hasPlaces ? '$_places saved' : 'No saved places yet',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle(text: 'Export'),
          const SizedBox(height: 8),
          Text(
            'Your saved places as a map file, for other apps',
            style: AppText.bodyFaint,
          ),
          const SizedBox(height: 16),
          // Dimmed rather than without a tap, which would change its padding.
          IgnorePointer(
            ignoring: !_hasPlaces,
            child: Opacity(
              opacity: _hasPlaces ? 1 : 0.5,
              child: SettingsCard(
                child: SettingsTile(
                  icon: LucideIcons.fileOutput,
                  title: 'Export places',
                  subtitle: _hasPlaces
                      ? 'All $_places, then share or save the file'
                      : 'Save a place first to export it',
                  trailingIcon: LucideIcons.share2,
                  onPressed: onExport,
                ),
              ),
            ),
          ),
          const SizedBox(height: 32),
          const SectionTitle(text: 'Import'),
          const SizedBox(height: 8),
          Text(
            'Pins from a map file, added to your saved places',
            style: AppText.bodyFaint,
          ),
          const SizedBox(height: 16),
          SettingsCard(
            child: SettingsTile(
              icon: LucideIcons.fileInput,
              title: 'Import places',
              subtitle: 'From a ${GeoFileFormat.importable} file',
              trailingIcon: LucideIcons.folderOpen,
              onPressed: onImport,
            ),
          ),
          const SizedBox(height: 32),
          const SectionTitle(text: 'How it works'),
          const SizedBox(height: 16),
          const RuleLine(
            icon: LucideIcons.mapPin,
            text:
                'Each place is a pin with its name and position, which any '
                'map app can read.',
          ),
          const RuleLine(
            icon: LucideIcons.smartphone,
            text:
                'Between Transportia+ phones, aliases, icons and stops come '
                'along too.',
          ),
          const RuleLine(
            icon: LucideIcons.listPlus,
            text:
                'Importing only adds. You pick which pins to keep; places '
                'you already saved stay as they are.',
          ),
          const RuleLine(
            icon: LucideIcons.route,
            text: 'Lines, areas and tracks in a file are left out.',
          ),
        ],
      ),
    );
  }
}
