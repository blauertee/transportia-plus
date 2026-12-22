import 'package:flutter/widgets.dart';

/// Every size and weight text in the app is drawn in.
///
/// A format is a size and a weight and nothing else: colour, height and
/// letter spacing are the caller's, added with `copyWith`. What a text *is*
/// (a heading, a row's title, a hint) is named in `AppText`, on top of these.
///
/// The names follow the sizes, from [display] down to [tiny]; a suffix gives
/// the weight, and no suffix is the regular weight. Bold is for headings, 16
/// and up; below that, emphasis is semibold. Two weights that close side by
/// side read as one wavering weight, not two.
///
/// `test/theme/text_formats_test.dart` fails on any `fontSize` or
/// `fontWeight` written outside `lib/theme/`. Before adding a format here,
/// check whether the text could use one that is.
abstract final class TextFormats {
  /// The large title at the top of a screen.
  static const display = TextStyle(fontSize: 28, fontWeight: FontWeight.w800);

  /// The one thing a view is about: the welcome, the time being picked.
  static const largeTitle = TextStyle(
    fontSize: 24,
    fontWeight: FontWeight.w700,
  );

  /// A section title.
  static const title = TextStyle(fontSize: 20, fontWeight: FontWeight.w700);

  /// The title in the app bar, and of an empty screen.
  static const headline = TextStyle(fontSize: 18, fontWeight: FontWeight.w700);

  static const callout = TextStyle(fontSize: 16);
  static const calloutMedium = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w500,
  );
  static const calloutBold = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w700,
  );

  static const subheadline = TextStyle(fontSize: 15);
  static const subheadlineMedium = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w500,
  );
  static const subheadlineSemibold = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w600,
  );

  /// The app's default text: what a [Text] with no style is drawn in.
  static const body = TextStyle(fontSize: 14);
  static const bodyMedium = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w500,
  );
  static const bodySemibold = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w600,
  );

  static const footnote = TextStyle(fontSize: 13);
  static const footnoteMedium = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w500,
  );
  static const footnoteSemibold = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w600,
  );

  static const caption = TextStyle(fontSize: 12);
  static const captionMedium = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w500,
  );
  static const captionSemibold = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w600,
  );

  /// The smallest text: a scale's ends, a line's name on the Mesh.
  static const tiny = TextStyle(fontSize: 11);
  static const tinySemibold = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w600,
  );
}

extension LineHeight on TextStyle {
  /// This style on lines [height] tall, for text that has to line up with
  /// something of that height beside it.
  TextStyle onLine(double height) => copyWith(height: height / fontSize!);
}
