import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';
import '../providers/theme_provider.dart';

class AppColors {
  static Color accentOf(BuildContext context) {
    try {
      return context.watch<ThemeProvider>().accentColor;
    } catch (_) {
      // Left unlogged: this runs in build, and no provider above is the
      // expected case for widgets drawn outside the app shell.
      final provider = ThemeProvider.instance;
      if (provider != null) {
        return provider.accentColor;
      }
      try {
        return context.read<ThemeProvider>().accentColor;
      } catch (_) {
        // Left unlogged for the same reason.
        return accent;
      }
    }
  }

  static Color get accent => ThemeProvider.defaultAccentColor;
  static const Color solidBlack = Color(0xFF000000);
  static const Color solidWhite = Color(0xFFFFFFFF);

  /// Disruption: a departure that has gone, or a cancelled service. Muted
  /// rather than alarming, and fixed across themes so it reads the same
  /// whatever accent the user picked.
  static const Color disrupted = Color(0xFFE57373);

  /// A cancelled service, wherever it is spelled out in words. Stronger than
  /// [disrupted], which marks a departure merely gone.
  static const Color cancelled = Color(0xFFD32F2F);

  /// The warning card a service alert is printed on. Fixed hues rather than
  /// theme colours, because a warning that borrows the accent stops looking
  /// like a warning.
  static Color get alertBackground =>
      _isDark ? const Color(0xFF2D2200) : const Color(0xFFFFF3CD);
  static Color get alertBorder =>
      _isDark ? const Color(0xFFB8860B) : const Color(0xFFFFC107);
  static Color get alertIcon =>
      _isDark ? const Color(0xFFFFC107) : const Color(0xFFF57C00);

  /// An action that deletes something: a removal's label, a confirm that
  /// removes. Strong enough to read as text on the card behind it, in
  /// either theme, which [disrupted] is not on white.
  static Color get destructive => _isDark ? disrupted : cancelled;

  /// Getting in after the time asked to be there by. The red of what does
  /// not work out, a missed change or a cancelled ride, and not the amber of
  /// a caution: no connection it marks does what was asked. It is written
  /// in, so it has to read as text in either theme.
  static Color get tooLate => _isDark ? disrupted : cancelled;

  /// A label on a filled accent or [destructive] button. On the dark
  /// theme those fills are light, and white on them cannot be read.
  static Color get onFill =>
      _isDark ? ThemeProvider.darkBackground : solidWhite;

  static bool get _isDark => ThemeProvider.instance?.isDark ?? false;

  static Color get black =>
      _resolveThemeColor((provider) => provider.textColor, solidBlack);
  static Color get white =>
      _resolveThemeColor((provider) => provider.backgroundColor, solidWhite);

  /// Text that explains: a hint, a label, a line under another. Quieter than
  /// [black], and still easy to read.
  static Color get muted => black.withValues(alpha: 0.6);

  /// The quietest text that is meant to be read. It keeps the 4.5:1 contrast
  /// small text needs on the background, in either theme; anything fainter
  /// is for what is over, taken or switched off.
  static Color get faint => black.withValues(alpha: 0.55);

  /// The fill of a control that is there to tap but not picked: a Cancel,
  /// a segment, a chip.
  static Color get controlFill => black.withValues(alpha: 0.05);

  /// The rule that separates one surface from the next — a card border, a
  /// divider, the outline of an unselected control. Everywhere it appears it
  /// means the same thing: an edge, not a mark.
  static Color get hairline => black.withValues(alpha: 0.1);

  /// The fill behind something the user has selected, in whichever accent
  /// they picked. Enough tint to read as chosen, not enough to compete with
  /// the text on top of it.
  static Color accentWash(Color accent) => accent.withValues(alpha: 0.12);

  static Color _resolveThemeColor(
    Color Function(ThemeProvider provider) resolver,
    Color fallback,
  ) {
    final provider = ThemeProvider.instance;
    if (provider == null) {
      return fallback;
    }
    return resolver(provider);
  }
}
