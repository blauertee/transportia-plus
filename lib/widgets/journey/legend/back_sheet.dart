import 'package:flutter/widgets.dart';

import '../../../navigation/routes.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/text_formats.dart';
import '../../../theme/ui_icons.dart';
import '../../../utils/line_branches.dart';
import '../../../utils/line_words.dart';
import '../../../utils/time_utils.dart';
import '../../sheet_option.dart';
import '../line/back_icon.dart';
import '../line/branch_row.dart' show kSwitchWord;

/// What the sign of a way back on to a later train of the journey shown means,
/// with the times of this one. It answers with what the picked option does.
class BackSheet extends StatelessWidget with Sheet<VoidCallback> {
  const BackSheet(
    this.branch, {
    super.key,
    required this.onSwitch,
    required this.onAllSigns,
  });

  final LineBranch branch;
  final VoidCallback onSwitch;
  final VoidCallback onAllSigns;

  @override
  String get routeLabel => 'About this way';

  @override
  Widget build(BuildContext context) {
    final ride = branch.ride;
    return ActionSheetCard(
      title: 'Back on ${rideLabel(branch.way.backOn!)}',
      subtitle:
          'With ${rideLabel(ride)} at '
          '${formatTime(ride.startTime, tz: ride.from.tz)}',
      options: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Row(
            children: [
              ExcludeSemantics(
                child: BackIcon(size: 40, color: AppColors.black),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Text(
                  backOnWords(branch.way),
                  style: TextFormats.body.copyWith(color: AppColors.black),
                ),
              ),
            ],
          ),
        ),
        for (final option in [
          SheetOption(
            icon: UiIcons.next,
            title: '$kSwitchWord to this way',
            onTap: onSwitch,
          ),
          SheetOption(
            icon: UiIcons.info,
            title: 'All signs',
            onTap: onAllSigns,
          ),
        ])
          option.tapping((action) => answer(context, action)),
      ],
    );
  }
}
