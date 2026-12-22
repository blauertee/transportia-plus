import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../models/geo_file_format.dart';
import '../navigation/routes.dart';
import '../providers/theme_provider.dart';
import '../services/favorites_service.dart';
import '../services/file_exchange.dart';
import '../theme/app_text.dart';
import '../utils/app_log.dart';
import '../utils/file_too_large.dart';
import '../utils/place_files/place_files.dart';
import '../widgets/app_screen.dart';
import '../widgets/choice_sheet.dart';
import '../widgets/rule_line.dart';
import '../widgets/section_title.dart';
import '../widgets/settings_card.dart';
import '../widgets/settings_tile.dart';
import '../widgets/validation_toast.dart';
import 'import_places_screen.dart';

const String _kLog = 'GeoData';

IconData _iconOf(GeoFileFormat format) => switch (format) {
  GeoFileFormat.kmz => LucideIcons.fileArchive,
  GeoFileFormat.kml => LucideIcons.fileCode,
  GeoFileFormat.gpx => LucideIcons.navigation,
  GeoFileFormat.geoJson => LucideIcons.braces,
};

/// Where the rider takes their saved places to other map apps as a file,
/// and brings pins from one in.
class GeoDataScreen extends StatefulWidget with Screen<Never> {
  const GeoDataScreen({super.key, this.files = const FileExchange()});

  /// The screen's title, and the label of the settings tile that opens it.
  static const String title = 'Geo Data';

  final FileExchange files;

  @override
  State<GeoDataScreen> createState() => _GeoDataScreenState();
}

class _GeoDataScreenState extends State<GeoDataScreen> {
  /// An export or import is under way; taps wait for it.
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    unawaited(FavoritesService.getFavorites());
  }

  /// Runs [action] unless another is under way.
  Future<void> _whileBusy(Future<void> Function() action) async {
    if (_isBusy) return;
    _isBusy = true;
    try {
      await action();
    } finally {
      _isBusy = false;
    }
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
    try {
      final places = await FavoritesService.getFavorites();
      if (places.isEmpty) return;
      AppLog.info(
        _kLog,
        'Exporting ${places.length} place(s) as ${format.name}',
      );
      await widget.files.share(
        bytes: encodePlaces(places, format),
        fileName: placeFileName(format, DateTime.now()),
        mimeType: format.mimeType,
      );
    } catch (e, stackTrace) {
      AppLog.error(_kLog, 'Failed: export', error: e, stackTrace: stackTrace);
      if (mounted) showValidationToast(context, 'Could not export your places');
    }
  }

  Future<void> _import() async {
    final PickedFile? file;
    try {
      file = await widget.files.pick();
    } on FileTooLarge {
      if (mounted) showValidationToast(context, 'That file is too large');
      return;
    } catch (e, stackTrace) {
      AppLog.error(_kLog, 'Failed: pick', error: e, stackTrace: stackTrace);
      if (mounted) showValidationToast(context, 'Could not open that file');
      return;
    }
    if (file == null || !mounted) return;

    final List<FavoritePlace> found;
    try {
      found = decodePlaces(file.bytes, now: DateTime.now());
    } on FileTooLarge {
      showValidationToast(context, 'That file is too large');
      return;
    } on UnreadablePlaceFile catch (e) {
      AppLog.warning(_kLog, 'Unreadable file', error: e);
      showValidationToast(context, 'Not a ${GeoFileFormat.importable} file');
      return;
    }
    if (found.isEmpty) {
      showValidationToast(context, 'There are no pins in that file');
      return;
    }

    final saved = await FavoritesService.getFavorites();
    final alreadySaved = {
      for (final place in found)
        if (saved.any(place.isSameSpotAs)) place.id,
    };
    if (!mounted) return;
    if (alreadySaved.length == found.length) {
      showValidationToast(context, 'Every pin in that file is already saved');
      return;
    }
    final picked = await context.open(
      ImportPlacesScreen(
        fileName: file.name,
        found: found,
        alreadySavedIds: alreadySaved,
      ),
    );
    if (picked == null || picked.isEmpty) return;
    final added = await FavoritesService.addAll(picked);
    AppLog.info(_kLog, 'Imported $added place(s)');
    if (mounted) {
      showConfirmationToast(
        context,
        added == 1 ? 'Added 1 place' : 'Added $added places',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: FavoritesService.favoritesListenable,
      builder: (context, places, _) => GeoDataView(
        placeCount: places.length,
        onExport: () => unawaited(_whileBusy(_export)),
        onImport: () => unawaited(_whileBusy(_import)),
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

  String get _exportDetail => switch (placeCount) {
    0 => 'Save a place first to export it',
    1 => 'Your saved place, then share or save the file',
    _ => 'All $_places, then share or save the file',
  };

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
                  subtitle: _exportDetail,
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
