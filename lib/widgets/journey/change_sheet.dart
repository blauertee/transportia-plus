import 'package:flutter/widgets.dart';

import '../../navigation/routes.dart';
import '../../theme/app_text.dart';
import '../../theme/ui_icons.dart';
import '../../utils/change_facts.dart';
import '../../utils/journey_line.dart';
import '../../utils/leg_notices.dart';
import '../../utils/line_words.dart';
import '../../utils/street_ride.dart';
import '../sheet_option.dart';
import 'leg_notice_stack.dart';
import 'legend/change_picture.dart';

/// What a walk, a change or a way by bike on the itinerary is, in full, and
/// what can be done there. It answers with what the picked option does.
class ChangeSheet extends StatelessWidget with Sheet<VoidCallback> {
  const ChangeSheet({
    super.key,
    required this.line,
    required this.step,
    this.onMap,
    this.onBackup,
    this.onOtherWays,
    this.onShowAnyway,
    this.onHide,
    required this.onAllSigns,
  });

  final JourneyLine line;

  /// A place with the way from it, or a ride [Leg.isOnWheels].
  final int step;

  /// Shows the way on the map; null where there is none to show.
  final VoidCallback? onMap;

  /// Plans another way on from here; null where that isn't offered.
  final VoidCallback? onBackup;

  /// Finds other ways once this one can't be taken, and what that is called;
  /// null where it can.
  final ({String label, VoidCallback onTap})? onOtherWays;

  /// Shows the rest of a journey that breaks here all the same, or folds it
  /// away again; null where that isn't the question.
  final VoidCallback? onShowAnyway;
  final VoidCallback? onHide;

  final VoidCallback onAllSigns;

  @override
  String get routeLabel => 'About this change';

  LineStep get _here => line.steps[step];

  /// What it is made of; null by bike or car, which has no parts.
  ChangeFacts? get _facts =>
      _here.ride == null ? ChangeFacts.of(line, step) : null;

  String _titleOf(ChangeFacts? facts) => switch (_here.ride) {
    final ride? => wheelsName(ride),
    null => facts?.title ?? _here.name,
  };

  String _subtitleOf(ChangeFacts? facts) {
    if (_here.ride case final ride?) return wheelsInWords(ride);
    final name = (facts?.from ?? _here).name;
    return switch (facts?.boards) {
      final other? => '$name to $other',
      null => name,
    };
  }

  @override
  Widget build(BuildContext context) {
    final facts = _facts;
    final leg = _here.ride ?? facts?.from.walk;
    final platforms = _here.ride != null || leg == null
        ? null
        : platformWords(leg);
    // What the picture says is not said again.
    final notices = leg == null ? const <LegNotice>[] : legNotices(leg);
    return ActionSheetCard(
      title: _titleOf(facts),
      subtitle: _subtitleOf(facts),
      options: [
        if (facts != null && facts.look != ChangeLook.cancelled)
          ChangePicture(facts),
        if (platforms != null || notices.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                if (platforms != null)
                  Text(platforms, style: AppText.bodyMuted),
                LegNoticeStack(notices),
              ],
            ),
          ),
        for (final option in [
          if (onShowAnyway case final onTap?)
            SheetOption(
              icon: UiIcons.expand,
              // One that doesn't run can only be read.
              title: line.missed == null ? 'See its stops' : 'Show it anyway',
              onTap: onTap,
            ),
          if (onHide case final onTap?)
            SheetOption(
              icon: UiIcons.collapse,
              title: 'Hide the rest again',
              onTap: onTap,
            ),
          if (onBackup case final onTap?)
            SheetOption(
              icon: UiIcons.backup,
              // As the Mesh draws it: running down.
              turnIcon: true,
              title: 'Backup from here',
              onTap: onTap,
            ),
          if (onOtherWays case (:final label, :final onTap))
            SheetOption(icon: UiIcons.search, title: label, onTap: onTap),
          if (onMap case final onTap?)
            SheetOption(
              icon: UiIcons.map,
              title: 'Show the way on the map',
              onTap: onTap,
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
