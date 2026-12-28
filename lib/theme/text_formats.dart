import 'package:flutter/widgets.dart';

/// Every size and weight text in the app is drawn in.
///
/// A format is a size and a weight and nothing else: colour, height and
/// letter spacing are the caller's, added with `copyWith`. What a text *is*
/// (a heading, a row's title, a hint) is named in `AppText`, on top of these.
///
/// The names follow the sizes, from [display] down to [tiny], and a suffix
/// gives the weight. Bold is for headings, and for the start and finish of a
/// search: the large sizes are, so there no suffix is bold; from [callout]
/// down no suffix is regular, as most text is.
///
/// Medium is for the one line of a card or a stop the eye should land on (a
/// station on the itinerary, a saved trip's name), and for labels on a fill:
/// buttons and line badges. Anything else that should stand out does so by
/// its colour or its place, not its weight.
///
/// `test/theme/text_formats_test.dart` fails on any `fontSize` or
/// `fontWeight` written outside `lib/theme/`. Before adding a format here,
/// check whether the text could use one that is.
abstract final class TextFormats {
  /// The large title at the top of a screen.
  static const display = TextStyle(fontSize: 28, fontWeight: FontWeight.w800);

  /// The one thing a view is about: the welcome.
  static const largeTitle = TextStyle(
    fontSize: 24,
    fontWeight: FontWeight.w700,
  );

  /// A figure as large: the time on the picker's wheels.
  static const largeTitleRegular = TextStyle(fontSize: 24);

  /// A section title.
  static const title = TextStyle(fontSize: 20, fontWeight: FontWeight.w700);

  /// A figure as large: when a journey leaves and arrives.
  static const titleRegular = TextStyle(fontSize: 20);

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

  /// The app's default text: what a [Text] with no style is drawn in.
  static const body = TextStyle(fontSize: 14);
  static const bodyMedium = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w500,
  );

  /// The one thing in a line of [body] that needs doing something about: a
  /// change that is tight, a ride that is missed.
  static const bodyBold = TextStyle(fontSize: 14, fontWeight: FontWeight.w700);

  static const footnote = TextStyle(fontSize: 13);
  static const footnoteMedium = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w500,
  );

  static const caption = TextStyle(fontSize: 12);
  static const captionMedium = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w500,
  );

  /// The smallest text: a scale's ends, a station's name on the Mesh.
  static const tiny = TextStyle(fontSize: 11);

  /// The small caps over a group; see `AppText.groupHeading`.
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
