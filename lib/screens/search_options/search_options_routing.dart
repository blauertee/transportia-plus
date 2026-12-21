import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../models/routing_options.dart';
import '../../models/transitous/enums.dart';
import '../../models/transitous/server_config.dart';
import '../../widgets/app_toggle_switch.dart';
import '../../widgets/options/icon_controls.dart';
import '../../widgets/choice_sheet.dart';
import '../../widgets/options/choice_card.dart';
import 'search_options_rows.dart';

/// How transfers are walked, and how much slack each one gets.
class SearchOptionsTransfersGroup extends StatelessWidget {
  const SearchOptionsTransfersGroup({
    super.key,
    required this.options,
    required this.capabilities,
    required this.onChanged,
  });

  final RoutingOptions options;
  final ServerConfig capabilities;
  final ValueChanged<RoutingOptions> onChanged;

  /// The most extra time the slider offers per transfer.
  static const int _maxBufferMinutes = 30;

  @override
  Widget build(BuildContext context) {
    final minutes = options.additionalTransferTime.inMinutes;
    return OptionsGroup(
      title: 'Transfers',
      children: [
        // A server without street routing cannot route transfers, so
        // offering the switch would be misleading.
        if (capabilities.hasRoutedTransfers)
          OptionsRow(
            icon: LucideIcons.footprints,
            label: 'Walk real paths',
            description:
                'Route transfers on foot instead of using the '
                'timetable’s fixed times.',
            onTap: () => onChanged(
              options.copyWith(useRoutedTransfers: !options.useRoutedTransfers),
            ),
            trailing: AppToggleSwitch(
              value: options.useRoutedTransfers,
              onChanged: (value) =>
                  onChanged(options.copyWith(useRoutedTransfers: value)),
            ),
          ),
        OptionsRow(
          icon: LucideIcons.clock4,
          label: 'Extra time per transfer',
          value: minutes == 0 ? 'None' : '$minutes min',
          muted: minutes == 0,
          below: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OptionSlider(
                value: minutes.toDouble(),
                max: _maxBufferMinutes.toDouble(),
                divisions: _maxBufferMinutes,
                semanticLabel: 'Extra time per transfer',
                onChanged: (value) => onChanged(
                  options.copyWith(
                    additionalTransferTime: Duration(minutes: value.round()),
                  ),
                ),
              ),
              const SliderScaleLabels(labels: ['0', '15', '30 min']),
            ],
          ),
        ),
      ],
    );
  }
}

/// How hard street legs avoid inclines. Only offered by a server with
/// elevation data, which would otherwise ignore it.
class SearchOptionsInclineGroup extends StatelessWidget {
  const SearchOptionsInclineGroup({
    super.key,
    required this.options,
    required this.onChanged,
  });

  final RoutingOptions options;
  final ValueChanged<RoutingOptions> onChanged;

  static const List<ChoiceOption<ElevationCosts>> _choices = [
    ChoiceOption(
      value: ElevationCosts.none,
      label: 'No detours',
      icon: LucideIcons.moveRight,
      subtitle: 'The shortest way, hills and all',
    ),
    ChoiceOption(
      value: ElevationCosts.low,
      label: 'Small detours',
      icon: LucideIcons.cornerRightUp,
      subtitle: 'A little further, to skip the steepest climbs',
    ),
    ChoiceOption(
      value: ElevationCosts.high,
      label: 'Large detours',
      icon: LucideIcons.route,
      subtitle: 'Much further if need be, to avoid climbs',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return OptionsGroup(
      title: 'Hills',
      description: 'Trades a longer route for a flatter one.',
      children: [
        ChoiceCard(
          icon: LucideIcons.mountain,
          title: 'Avoid steep inclines',
          choices: _choices,
          selected: options.elevationCosts,
          onChanged: (costs) =>
              onChanged(options.copyWith(elevationCosts: costs)),
        ),
      ],
    );
  }
}

/// Whether riding a bike to and from the station also puts it on the train.
class SearchOptionsBikeGroup extends StatelessWidget {
  const SearchOptionsBikeGroup({
    super.key,
    required this.options,
    required this.onChanged,
  });

  final RoutingOptions options;
  final ValueChanged<RoutingOptions> onChanged;

  @override
  Widget build(BuildContext context) {
    return OptionsGroup(
      title: 'Bike',
      children: [
        OptionsRow(
          icon: LucideIcons.bike,
          label: 'Take the bike on board automatically',
          description:
              'With a bike at both ends of the journey, only offer services '
              'that carry bicycles. Off, you decide per search.',
          onTap: () => onChanged(
            options.copyWith(autoBikeCarriage: !options.autoBikeCarriage),
          ),
          trailing: AppToggleSwitch(
            value: options.autoBikeCarriage,
            onChanged: (value) =>
                onChanged(options.copyWith(autoBikeCarriage: value)),
          ),
        ),
      ],
    );
  }
}

/// Whether every search also looks further to and from the station, to
/// offer routes that walk or ride longer but arrive sooner.
class SearchOptionsStationReachGroup extends StatelessWidget {
  const SearchOptionsStationReachGroup({
    super.key,
    required this.options,
    required this.onChanged,
  });

  final RoutingOptions options;
  final ValueChanged<RoutingOptions> onChanged;

  @override
  Widget build(BuildContext context) {
    final on = options.lookFurtherForFasterRoutes;
    return OptionsGroup(
      title: 'To and from the station',
      children: [
        OptionsRow(
          icon: LucideIcons.zap,
          label: 'Look further for faster routes',
          description:
              'Each search also tries up to 1 h to and from the station, '
              'and tells you when that arrives sooner.',
          onTap: () =>
              onChanged(options.copyWith(lookFurtherForFasterRoutes: !on)),
          trailing: AppToggleSwitch(
            value: on,
            onChanged: (value) =>
                onChanged(options.copyWith(lookFurtherForFasterRoutes: value)),
          ),
        ),
      ],
    );
  }
}
