import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../environment.dart';
import '../models/backup_summary.dart';
import '../navigation/routes.dart';
import '../providers/theme_provider.dart';
import '../services/favorites_service.dart';
import '../services/recent_trips_service.dart';
import '../services/saved_places_service.dart';
import '../services/saved_trips_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../widgets/app_screen.dart';
import '../widgets/rule_line.dart';
import '../widgets/section_title.dart';
import '../widgets/settings_card.dart';
import '../widgets/settings_tile.dart';
import '../widgets/validation_toast.dart';

/// The name an export is saved under on [day].
String backupFileName(DateTime day) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'transportia-backup-${day.year}-${two(day.month)}-${two(day.day)}'
      '.json';
}

/// Where the rider saves everything the app keeps to one file, and puts a
/// file like it back.
class BackupScreen extends StatefulWidget with Screen<Never> {
  const BackupScreen({super.key});

  /// The screen's title, and the label of the settings tile that opens it.
  static const String title = '${Environment.appName} backup';

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  BackupSummary? _summary;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final places = await FavoritesService.getFavorites();
    final saved = await SavedTripsService.getSavedTrips();
    final recent = await RecentTripsService.getRecentTrips();
    var searches = 0;
    for (final bucket in SavedPlacesBucket.values) {
      searches += (await SavedPlacesService.loadPlaces(bucket: bucket)).length;
    }
    if (!mounted) return;
    setState(() {
      _summary = BackupSummary(
        savedPlaces: places.length,
        savedTrips: saved.length,
        recentTrips: recent.length + searches,
      );
    });
  }

  void _export() {
    // TODO(#138): write the backup and hand it to the share sheet.
    showValidationToast(context, 'Backups are not ready yet');
  }

  void _restore() {
    // TODO(#138): pick a file, read it, ask RestoreBackupDialog, restore.
    showValidationToast(context, 'Restoring is not ready yet');
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    if (summary == null) {
      return const AppScreen.page(
        icon: LucideIcons.databaseBackup,
        title: BackupScreen.title,
        body: SizedBox.shrink(),
      );
    }
    return BackupView(
      summary: summary,
      fileName: backupFileName(DateTime.now()),
      onExport: _export,
      onRestore: _restore,
    );
  }
}

/// The backup page as it stands, with what each action does passed in.
class BackupView extends StatelessWidget {
  const BackupView({
    super.key,
    required this.summary,
    required this.fileName,
    required this.onExport,
    required this.onRestore,
  });

  /// What a backup made now would hold.
  final BackupSummary summary;

  /// The name an export made now gets.
  final String fileName;
  final VoidCallback onExport;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    return AppScreen.page(
      icon: LucideIcons.databaseBackup,
      title: BackupScreen.title,
      subtitle: 'Everything the app keeps, in one file',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle(text: 'In a backup'),
          const SizedBox(height: 16),
          BackupContentsCard(summary: summary),
          const SizedBox(height: 32),
          const SectionTitle(text: 'Back up'),
          const SizedBox(height: 8),
          Text(
            'One file to keep safe, or to move to another phone',
            style: AppText.bodyFaint,
          ),
          const SizedBox(height: 16),
          SettingsCard(
            child: SettingsTile(
              icon: LucideIcons.databaseBackup,
              title: 'Export backup',
              subtitle: fileName,
              trailingIcon: LucideIcons.share2,
              onPressed: onExport,
            ),
          ),
          const SizedBox(height: 32),
          const SectionTitle(text: 'Restore'),
          const SizedBox(height: 8),
          Text(
            'Puts a backup back in place of what this phone holds',
            style: AppText.bodyFaint,
          ),
          const SizedBox(height: 16),
          SettingsCard(
            child: SettingsTile(
              icon: LucideIcons.archiveRestore,
              title: 'Restore backup',
              subtitle: 'From a ${Environment.appName} backup file',
              trailingIcon: LucideIcons.folderOpen,
              onPressed: onRestore,
            ),
          ),
          const SizedBox(height: 32),
          const SectionTitle(text: 'How it works'),
          const SizedBox(height: 16),
          const RuleLine(
            icon: LucideIcons.lock,
            text:
                'The file is not encrypted: anyone who has it can read your '
                'places and trips.',
          ),
          const RuleLine(
            icon: LucideIcons.arrowLeftRight,
            text:
                'Restoring replaces, it does not merge. To add places to the '
                'ones you have, use Geo data.',
          ),
          const RuleLine(
            icon: LucideIcons.history,
            text:
                'Backups from older versions are brought up to date. One from '
                'a newer version needs the app updated first.',
          ),
          const RuleLine(
            icon: LucideIcons.calendarSync,
            text:
                'Calendar sync belongs to this phone: switch it on again '
                'after restoring.',
          ),
          const RuleLine(
            icon: LucideIcons.eraser,
            text: 'Caches and your last known position are left out.',
          ),
        ],
      ),
    );
  }
}

/// What a backup holds, one line per kind, with how many of each.
class BackupContentsCard extends StatelessWidget {
  const BackupContentsCard({super.key, required this.summary});

  final BackupSummary summary;

  @override
  Widget build(BuildContext context) {
    final rows = [
      (LucideIcons.mapPin, 'Saved places', '${summary.savedPlaces}'),
      (LucideIcons.bookmark, 'Saved trips', '${summary.savedTrips}'),
      (
        LucideIcons.history,
        'Recent trips and searches',
        '${summary.recentTrips}',
      ),
      (LucideIcons.settings2, 'Settings and servers', 'All'),
    ];
    return SettingsCard(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          children: [
            for (final (i, (icon, label, count)) in rows.indexed) ...[
              if (i > 0)
                Container(
                  height: 1,
                  margin: const EdgeInsets.only(left: 50, right: 16),
                  color: AppColors.hairline,
                ),
              _ContentsRow(icon: icon, label: label, count: count),
            ],
          ],
        ),
      ),
    );
  }
}

class _ContentsRow extends StatelessWidget {
  const _ContentsRow({
    required this.icon,
    required this.label,
    required this.count,
  });

  final IconData icon;
  final String label;
  final String count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Icon(icon, size: 20, color: AppColors.accentOf(context)),
          const SizedBox(width: 14),
          Expanded(child: Text(label, style: AppText.listTitle)),
          Text(count, style: AppText.bodyMuted),
        ],
      ),
    );
  }
}
