import 'package:flutter/widgets.dart';

import '../theme/app_text.dart';

/// The small caps over a group of rows or controls: "FAVOURITES",
/// "TRANSPORT". Every screen's groups are named in this one voice.
class GroupHeading extends StatelessWidget {
  const GroupHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(text.toUpperCase(), style: AppText.groupHeading),
  );
}
