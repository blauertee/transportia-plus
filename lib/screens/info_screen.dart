import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/ui_icons.dart';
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
    final shade = context.watch<ThemeProvider>().isDark ? 'dark' : 'light';
    return AppScreen.page(
      icon: UiIcons.info,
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
            UiIcons.bug,
            Environment.issueTrackerUrl,
          ),
          if (Environment.contactEmail.isNotEmpty)
            _buildContactItem(
              context,
              'Email',
              Environment.contactEmail,
              UiIcons.email,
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
          _buildCredits([
            ('Transitous', 'Public transit routing service', 'transitous'),
            ('MapLibre GL', 'Mapping platform', 'maplibre_$shade'),
            ('Lucide Icons', 'Icon library', 'lucide_$shade'),
          ]),
          const SizedBox(height: 8),
          // The licence asks for the author's name.
          Text(
            'Transitous logo by Mathis Brüchert, CC BY-SA 4.0',
            style: TextFormats.caption.copyWith(color: AppColors.faint),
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
          trailingIcon: UiIcons.openExternally,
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

  /// The projects the app is built on, each by its own logo, its name and
  /// what it does.
  Widget _buildCredits(List<(String, String, String)> credits) => SettingsCard(
    child: Column(
      children: [
        for (final (i, (name, description, logo)) in credits.indexed) ...[
          if (i > 0)
            Container(
              height: 1,
              margin: const EdgeInsets.only(left: 64, right: 16),
              color: AppColors.hairline,
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Image.asset(
                  'assets/images/credits/$logo.png',
                  width: 32,
                  height: 32,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: TextFormats.callout.copyWith(
                          color: AppColors.black,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(description, style: AppText.subtitle),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}
