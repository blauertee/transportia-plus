import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../navigation/routes.dart';
import '../environment.dart';
import '../providers/theme_provider.dart';
import '../theme/app_colors.dart';
import '../widgets/app_screen.dart';
import '../widgets/validation_toast.dart';
import '../theme/app_text.dart';
import '../utils/log_caught.dart';
import '../theme/text_formats.dart';
import '../widgets/settings_card.dart';
import '../widgets/settings_tile.dart';

class LegalScreen extends StatelessWidget with Screen<Never> {
  const LegalScreen({super.key});

  Future<void> _openUrl(BuildContext context, String url) async {
    try {
      final uri = Uri.parse(url);
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e, stackTrace) {
      logShownFailure(e, stackTrace, name: 'LegalScreen', context: 'open url');
      if (context.mounted) {
        showValidationToast(context, "Unable to open link.");
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();

    DateTime now = DateTime.now();
    int year = now.year;

    return AppScreen.page(
      icon: LucideIcons.scale,
      title: 'Legal',
      subtitle: 'Om nom nom nom 🍪',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildLegalCard(
            context: context,
            icon: LucideIcons.fileText,
            title: 'Terms of Service',
            description:
                'The terms and conditions for using ${Environment.appName}',
            onTap: () => _openUrl(context, Environment.termsUrl),
          ),
          const SizedBox(height: 12),
          _buildLegalCard(
            context: context,
            icon: LucideIcons.shieldCheck,
            title: 'Privacy Policy',
            description: 'What the app does and does not do with your data',
            onTap: () => _openUrl(context, Environment.privacyUrl),
          ),
          const SizedBox(height: 32),
          SettingsCard(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        LucideIcons.database,
                        size: 20,
                        color: AppColors.accentOf(context),
                      ),
                      const SizedBox(width: 8),
                      Text('Data collected', style: AppText.heading),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _buildDataItem(
                    'None at all, that\'s the best part!',
                    context,
                  ),
                  _buildDataItem(
                    'Third-party services may collect data as per their policies',
                    context,
                  ),
                  _buildDataItem(
                    'Tapping a search result on the map asks OpenStreetMap\'s '
                    'Nominatim which place it is, unless turned off under '
                    'Location',
                    context,
                  ),
                  _buildDataItem(
                    'For more details, see the Privacy Policy',
                    context,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Your data is never sold to third parties.',
                    style: TextFormats.footnoteSemibold.copyWith(
                      color: AppColors.accentOf(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 32),
          Center(
            child: Column(
              children: [
                Text(
                  '© $year Wafler.one and blauertee',
                  style: AppText.subtitle,
                ),
                const SizedBox(height: 4),
                Text(
                  'Free software under the GPL-3.0',
                  style: AppText.subtitle,
                ),
              ],
            ),
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _buildLegalCard({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String description,
    required VoidCallback onTap,
  }) => SettingsCard(
    child: SettingsTile(
      icon: icon,
      title: title,
      subtitle: description,
      trailingIcon: LucideIcons.externalLink,
      onPressed: onTap,
    ),
  );

  Widget _buildDataItem(String text, BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '• ',
            style: TextFormats.bodySemibold.copyWith(
              color: AppColors.accentOf(context),
            ),
          ),
          Expanded(child: Text(text, style: AppText.bodyMuted)),
        ],
      ),
    );
  }
}
