import 'package:flutter/widgets.dart';

import 'app_toggle_switch.dart';
import 'settings_card.dart';
import 'settings_tile.dart';

/// A setting that is simply on or off, on the page's faint card.
class ToggleCard extends StatelessWidget {
  const ToggleCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SettingsCard(
      // The whole card is the target, as every options row is; the switch
      // stays the one thing announced.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: () => onChanged(!value),
        child: SettingsTile(
          icon: icon,
          title: title,
          subtitle: subtitle,
          trailingIcon: null,
          trailing: AppToggleSwitch(value: value, onChanged: onChanged),
        ),
      ),
    );
  }
}
