part of '../map_screen.dart';

class _MapControlPills extends StatelessWidget {
  const _MapControlPills({
    required this.quickButton,
    required this.onLocate,
    required this.onSettings,
  });

  final _QuickButtonConfig quickButton;
  final VoidCallback onLocate;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final TextStyle quickLabelStyle = TextFormats.bodyMedium.copyWith(
      color: quickButton.color,
    );

    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        constraints: const BoxConstraints(maxWidth: 350),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _MapControlChip(
              onTap: quickButton.onTap,
              width: 116,
              leading: Icon(
                quickButton.icon,
                size: 16,
                color: quickButton.color,
              ),
              label: Text(
                quickButton.label,
                textAlign: TextAlign.center,
                style: quickLabelStyle,
              ),
            ),
            const SizedBox(width: 8),
            _MapControlChip(
              onTap: onLocate,
              width: 92,
              leading: Icon(
                LucideIcons.locate,
                size: 16,
                color: AppColors.black,
              ),
              label: Text(
                'Locate',
                textAlign: TextAlign.center,
                style: TextFormats.bodyMedium.copyWith(color: AppColors.black),
              ),
            ),
            const SizedBox(width: 8),
            _MapControlIconChip(
              onTap: onSettings,
              icon: LucideIcons.settings2,
              size: 40,
            ),
          ],
        ),
      ),
    );
  }
}

class _MapControlIconChip extends StatelessWidget {
  const _MapControlIconChip({
    required this.onTap,
    required this.icon,
    this.size = 40,
  });

  final VoidCallback onTap;
  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final iconSize = 16.0;
    return PillButton(
      onTap: onTap,
      padding: EdgeInsets.all(9),
      restingColor: AppColors.white,
      pressedColor: AppColors.white.withValues(alpha: 0.92),
      borderRadius: BorderRadius.circular(size / 2),
      borderColor: AppColors.hairline,
      child: SizedBox(
        width: iconSize,
        height: iconSize,
        child: Center(
          child: Icon(icon, size: iconSize, color: AppColors.black),
        ),
      ),
    );
  }
}

class _MapControlChip extends StatelessWidget {
  const _MapControlChip({
    required this.onTap,
    required this.leading,
    required this.label,
    this.width = 124,
  });

  final VoidCallback onTap;
  final Widget leading;
  final Widget label;
  final double width;

  @override
  Widget build(BuildContext context) {
    Widget content = _ChipContent(leading: leading, label: label);

    return PillButton(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      restingColor: AppColors.white,
      pressedColor: AppColors.white.withValues(alpha: 0.92),
      borderRadius: BorderRadius.circular(18),
      borderColor: AppColors.hairline,
      child: SizedBox(width: width, child: content),
    );
  }
}

class _ChipContent extends StatelessWidget {
  const _ChipContent({required this.leading, required this.label});

  final Widget leading;
  final Widget label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.max,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(width: 20, child: Center(child: leading)),
        const SizedBox(width: 6),
        Expanded(
          child: Align(alignment: Alignment.center, child: label),
        ),
      ],
    );
  }
}
