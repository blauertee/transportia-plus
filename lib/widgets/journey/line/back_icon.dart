import 'package:flutter/widgets.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/ui_icons.dart';

/// Another way gets back on to a later train of the one shown: what the Mesh
/// has for its ways to catch a train, and turned as there.
class BackIcon extends StatelessWidget {
  const BackIcon({super.key, this.size = kBackIcon, this.color});

  final double size;

  /// The accent where null: it can be tapped.
  final Color? color;

  /// The largest text would make it as big as the names beside it.
  static const double _mostGrown = 1.6;

  static double _grown(BuildContext context, double size) =>
      size * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, _mostGrown);

  @override
  Widget build(BuildContext context) => RotatedBox(
    quarterTurns: 2,
    child: Icon(
      UiIcons.waysToCatch,
      size: _grown(context, size),
      color: color ?? AppColors.accentOf(context),
    ),
  );
}

const double kBackIcon = 18;
