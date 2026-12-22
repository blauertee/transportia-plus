import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/backup_summary.dart';
import '../navigation/routes.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../utils/time_utils.dart';
import 'overlay_dialog.dart';
import '../theme/text_formats.dart';

/// Asked before a backup replaces what this phone holds: what goes and
/// what comes instead, side by side. Answers true to restore.
class RestoreBackupDialog extends StatelessWidget with Dialog<bool> {
  const RestoreBackupDialog({
    super.key,
    required this.onPhone,
    required this.inBackup,
  });

  /// What this phone holds now, and loses.
  final BackupSummary onPhone;

  /// What the picked file holds.
  final BackupSummary inBackup;

  @override
  String get routeLabel => 'Restore a backup';

  String? get _madeLine {
    final madeAt = inBackup.madeAt?.toLocal();
    if (madeAt == null) return null;
    final when = '${formatDayMonth(madeAt)} ${madeAt.year}';
    final version = inBackup.appVersion;
    return version == null ? 'Made $when' : 'Made $when · $version';
  }

  @override
  Widget build(BuildContext context) {
    return OverlayDialogCard(
      header: OverlayDialogHeader(
        icon: LucideIcons.archiveRestore,
        title: 'Replace this phone’s data?',
        subtitle: _madeLine,
      ),
      body: [
        _Comparison(onPhone: onPhone, inBackup: inBackup),
        const OverlayDialogText(
          'Settings are replaced too. To keep what is on this phone, export '
          'a backup of it first.',
        ),
      ],
      actions: OverlayDialogActions.destructive(
        confirmLabel: 'Restore',
        onCancel: () => answer(context, false),
        onConfirm: () => answer(context, true),
      ),
    );
  }
}

/// Each kind of data with how many this phone has and how many the backup
/// brings.
class _Comparison extends StatelessWidget {
  const _Comparison({required this.onPhone, required this.inBackup});

  final BackupSummary onPhone;
  final BackupSummary inBackup;

  @override
  Widget build(BuildContext context) {
    final header = AppText.caption.merge(TextFormats.captionSemibold);
    final rows = [
      ('Saved places', onPhone.savedPlaces, inBackup.savedPlaces),
      ('Saved trips', onPhone.savedTrips, inBackup.savedTrips),
      ('Recent trips', onPhone.recentTrips, inBackup.recentTrips),
    ];
    return Table(
      columnWidths: const {
        0: FlexColumnWidth(),
        1: IntrinsicColumnWidth(),
        2: IntrinsicColumnWidth(),
      },
      children: [
        TableRow(
          children: [
            const SizedBox.shrink(),
            _cell(Text('This phone', style: header)),
            _cell(Text('Backup', style: header)),
          ],
        ),
        for (final (label, now, then) in rows)
          TableRow(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(label, style: AppText.bodyMuted),
              ),
              _cell(Text('$now', style: AppText.bodyMuted)),
              _cell(
                Text(
                  '$then',
                  style: AppText.bodyStrong.copyWith(
                    color: AppColors.accentOf(context),
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _cell(Widget child) => Padding(
    padding: const EdgeInsets.only(left: 20, top: 6, bottom: 6),
    child: Align(alignment: Alignment.centerRight, child: child),
  );
}
