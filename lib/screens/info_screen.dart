import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../navigation/routes.dart';
import '../environment.dart';
import '../providers/theme_provider.dart';
import '../theme/app_colors.dart';
import '../utils/app_version.dart';
import '../widgets/app_screen.dart';
import '../widgets/section_title.dart';
import '../theme/app_text.dart';
import '../utils/log_caught.dart';
import '../theme/text_formats.dart';
import '../widgets/settings_card.dart';
import '../widgets/settings_tile.dart';

class InfoScreen extends StatelessWidget with Screen<Never> {
  const InfoScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appName = Environment.appName;
    context.watch<ThemeProvider>();
    return AppScreen.page(
      icon: LucideIcons.info,
      title: 'About $appName',
      subtitle: 'Version ${AppVersion.current}',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildCard(
            child: Text(
              '$appName is a frontend for any MOTIS server. MOTIS does the '
              'hard work of finding routes and timetables; $appName shows '
              'everything MOTIS gives you in a way that is easy to read. '
              'On top of that it offers the comforts only an app on your '
              'phone can, such as saved trips and your own preferences. '
              'Whatever is better solved on the server, $appName leaves '
              'to MOTIS.',
              style: TextFormats.subheadline.copyWith(
                height: 1.5,
                color: AppColors.black,
              ),
            ),
          ),
          const SizedBox(height: 24),
          const SectionTitle(text: 'Contact'),
          const SizedBox(height: 12),
          _buildContactItem(
            context,
            'Issue tracker',
            'github.com/blauertee/transportia-plus/issues',
            LucideIcons.github,
            Environment.issueTrackerUrl,
          ),
          if (Environment.contactEmail.isNotEmpty)
            _buildContactItem(
              context,
              'Email',
              Environment.contactEmail,
              LucideIcons.mail,
              'mailto:${Environment.contactEmail}',
            ),
          const SizedBox(height: 24),
          const SectionTitle(text: 'Open source credits'),
          const SizedBox(height: 12),
          Text(
            '$appName is built with the help of amazing open-source projects and APIs:',
            style: AppText.bodyMuted,
          ),
          const SizedBox(height: 12),
          _buildCreditItem(
            context,
            'Transitous',
            'Public transit routing service',
            LucideIcons.route,
          ),
          _buildCreditItem(
            context,
            'MapLibre GL',
            'Mapping platform',
            LucideIcons.map,
          ),
          _buildCreditItem(
            context,
            'Lucide Icons',
            'Icon library',
            LucideIcons.palette,
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _buildCard({required Widget child}) => SettingsCard(
    child: Padding(padding: const EdgeInsets.all(16), child: child),
  );

  Widget _buildContactItem(
    BuildContext context,
    String title,
    String value,
    IconData icon,
    String url,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SettingsCard(
        child: SettingsTile(
          icon: icon,
          title: title,
          subtitle: value,
          trailingIcon: LucideIcons.externalLink,
          onPressed: () async {
            try {
              final uri = Uri.parse(url);
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            } catch (e, stackTrace) {
              logCaught(
                e,
                stackTrace,
                name: 'InfoScreen',
                context: 'opening a link',
              );
            }
          },
        ),
      ),
    );
  }

  Widget _buildCreditItem(
    BuildContext context,
    String name,
    String description,
    IconData icon,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SettingsCard(
        child: SettingsTile(
          icon: icon,
          title: name,
          subtitle: description,
          trailingIcon: null,
        ),
      ),
    );
  }
}
