import 'package:flutter/widgets.dart';

import 'app_colors.dart';
import 'text_formats.dart';

/// Names for what a piece of text is, on top of the sizes and weights in
/// [TextFormats]: a format and the colour that goes with the role.
///
/// Only the roles that turned out to mean one thing wherever they appear are
/// named here. Text whose role does not match one of these builds its style
/// from a [TextFormats] format instead; a name that had to be stretched to
/// cover its call sites would be worse than the format it replaced.
///
/// Getters rather than constants: they read [AppColors.black], which follows
/// the theme.
abstract final class AppText {
  /// A section heading, and the title of a card or overlay.
  static TextStyle get heading =>
      TextFormats.calloutBold.copyWith(color: AppColors.black);

  /// The title line of a row in a list.
  static TextStyle get listTitle =>
      TextFormats.subheadlineSemibold.copyWith(color: AppColors.black);

  /// The line you are meant to read first inside a row or a card: a duration,
  /// a price, a headsign, a departure time.
  static TextStyle get bodyStrong =>
      TextFormats.bodySemibold.copyWith(color: AppColors.black);

  /// Body text that explains rather than states — a paragraph, a hint, an
  /// empty-list note.
  static TextStyle get bodyMuted =>
      TextFormats.body.copyWith(color: AppColors.muted);

  /// Quieter than [bodyMuted]: the description under a section title, and
  /// placeholder text for a screen with nothing to show yet.
  static TextStyle get bodyFaint =>
      TextFormats.body.copyWith(color: AppColors.faint);

  /// The subtitle under a title.
  static TextStyle get subtitle =>
      TextFormats.footnoteMedium.copyWith(color: AppColors.faint);

  /// Small print appended under a row's main content.
  static TextStyle get footnote =>
      TextFormats.footnote.copyWith(color: AppColors.muted);

  /// The small label naming a value beside or above it.
  static TextStyle get caption =>
      TextFormats.caption.copyWith(color: AppColors.muted);

  /// The small caps over a group of rows or controls; see `GroupHeading`.
  static TextStyle get groupHeading => TextFormats.tinySemibold.copyWith(
    letterSpacing: 0.7,
    color: AppColors.faint,
  );

  /// Something to tap that is only words: "See previous", "Dismiss".
  static TextStyle actionOf(BuildContext context) => TextFormats
      .subheadlineSemibold
      .copyWith(color: AppColors.accentOf(context));
}
