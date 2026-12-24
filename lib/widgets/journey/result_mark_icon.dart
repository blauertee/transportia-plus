import 'package:flutter/widgets.dart';

import '../../theme/app_colors.dart';
import '../../utils/result_marks.dart';

/// Says what a search result is the best of its search at. In the accent, as
/// the value it is about (the duration, the arrival, the changes) is too.
class ResultMarkIcon extends StatelessWidget {
  const ResultMarkIcon(this.mark, {super.key, this.size = 14});

  final ResultMark mark;

  final double size;

  @override
  Widget build(BuildContext context) => Icon(
    mark.icon,
    size: size,
    color: AppColors.accentOf(context),
    semanticLabel: mark.label,
  );
}
