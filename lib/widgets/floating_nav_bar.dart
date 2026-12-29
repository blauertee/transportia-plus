import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';
import '../theme/ui_icons.dart';
import '../providers/theme_provider.dart';
import '../theme/app_colors.dart';

class FloatingNavBar extends StatelessWidget {
  const FloatingNavBar({
    super.key,
    required this.currentIndex,
    required this.onIndexChanged,
    required this.visibility,
  });

  final int currentIndex;
  final ValueChanged<int> onIndexChanged;
  final double visibility;

  /// What the bar takes at the bottom of the screen, above the safe-area
  /// inset: its own height plus the margin it floats on.
  ///
  /// The bar is a sibling of the screens it sits over, so anything pinned to
  /// the bottom of one has to clear this itself or end up underneath.
  static const double reservedHeight = _barHeight + _barMargin;

  static const double _barHeight = 64;
  static const double _barMargin = 16;

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    final opacity = visibility.clamp(0.0, 1.0);
    final translateY = (1 - opacity) * 32;
    final blur = (1 - opacity) * 8.0;
    final scale = 0.92 + (opacity * 0.08);

    return IgnorePointer(
      ignoring: opacity < 0.1,
      child: Opacity(
        opacity: opacity,
        child: Transform.translate(
          offset: Offset(0, translateY),
          child: Transform.scale(
            scale: scale,
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
              child: Padding(
                padding: const EdgeInsets.only(
                  left: 16,
                  right: 16,
                  bottom: _barMargin,
                ),
                child: Container(
                  height: _barHeight,
                  decoration: BoxDecoration(
                    color: AppColors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.hairline),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x1F000000),
                        blurRadius: 24,
                        offset: Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _NavBarItem(
                        icon: UiIcons.searchTab,
                        label: 'Search',
                        isSelected: currentIndex == 0,
                        onTap: () => onIndexChanged(0),
                      ),
                      _NavBarItem(
                        icon: UiIcons.timetables,
                        label: 'Timetables',
                        isSelected: currentIndex == 1,
                        onTap: () => onIndexChanged(1),
                      ),
                      _NavBarItem(
                        icon: UiIcons.savedTrips,
                        label: 'Saved trips',
                        isSelected: currentIndex == 2,
                        onTap: () => onIndexChanged(2),
                      ),
                      _NavBarItem(
                        icon: UiIcons.settings,
                        label: 'Settings',
                        isSelected: currentIndex == 3,
                        onTap: () => onIndexChanged(3),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavBarItem extends StatefulWidget {
  const _NavBarItem({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final IconData icon;

  /// Read out: the bar shows the icon alone.
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  State<_NavBarItem> createState() => _NavBarItemState();
}

class _NavBarItemState extends State<_NavBarItem> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Semantics(
        button: true,
        selected: widget.isSelected,
        label: widget.label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: AnimatedScale(
            duration: const Duration(milliseconds: 100),
            scale: _pressed ? 0.92 : 1.0,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: widget.isSelected
                        ? AppColors.accentOf(context).withValues(alpha: 0.12)
                        : const Color(0x00000000),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    widget.icon,
                    size: 24,
                    color: widget.isSelected
                        ? AppColors.accentOf(context)
                        : AppColors.black.withValues(alpha: 0.4),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
