import 'package:flutter/widgets.dart';

import '../../models/itinerary.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../theme/journey_metrics.dart';
import '../../theme/readable_text_scaler.dart' show isTextLarge;
import '../../theme/text_formats.dart';
import '../../theme/ui_icons.dart';
import '../../utils/duration_formatter.dart';
import '../../utils/journey_line.dart';
import '../../utils/line_branches.dart';
import '../../utils/line_words.dart';
import '../../utils/time_utils.dart';
import '../custom_app_bar.dart';
import 'itinerary_strip.dart';
import 'journey_bars.dart';
import 'line/line_taps.dart' show kLineTarget;
import 'plan_tabs.dart';

/// One of the buttons beside the date or the strip.
class ItineraryBarButton extends StatelessWidget {
  const ItineraryBarButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;

  /// What a screen reader says it does.
  final String label;
  final VoidCallback onTap;

  static const double iconSize = 20;

  /// Around the icon, for a finger.
  static const double padding = (kLineTarget - iconSize) / 2;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(padding),
        child: Icon(icon, size: iconSize, color: AppColors.accentOf(context)),
      ),
    ),
  );
}

/// Back, the day and how long the journey takes, and [actions].
class ItineraryBar extends StatelessWidget {
  const ItineraryBar({
    super.key,
    required this.itinerary,
    required this.actions,
    this.isLost = false,
    this.arrives,
    this.fare,
  });

  final Itinerary itinerary;
  final Widget actions;

  /// The journey broke: nobody takes that long, or pays that, any more.
  final bool isLost;

  /// When and where the way that still works gets in, once this one doesn't.
  final PlaceTime? arrives;

  /// What it costs, after the duration.
  final Widget? fare;

  @override
  Widget build(BuildContext context) {
    final duration = formatDuration(itinerary.duration);
    final end = arrives ?? (at: itinerary.endTime, tz: itinerary.endTz);
    return CustomAppBar(
      title: formatDateRange(
        itinerary.startTime,
        end.at,
        startTz: itinerary.startTz,
        endTz: end.tz,
      ),
      subtitle: isLost
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  duration,
                  semanticsLabel: spokenWords(duration),
                  style: AppText.caption,
                ),
                if (fare case final fare?) ...[
                  Text(' · ', style: AppText.caption),
                  fare,
                ],
              ],
            ),
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 4),
      trailing: actions,
    );
  }
}

/// What a journey costs: only a figure, or with its fares what opens them.
class FareText extends StatelessWidget {
  const FareText({
    super.key,
    required this.itinerary,
    required this.isOpen,
    required this.onTap,
  });

  final Itinerary itinerary;

  /// Whether the fares show.
  final bool isOpen;
  final VoidCallback onTap;

  /// Null where the planner gave neither a price nor a fare.
  static FareText? of(
    Itinerary itinerary, {
    required bool isOpen,
    required VoidCallback onTap,
  }) => itinerary.hasTicketInfo || _priceOf(itinerary) != null
      ? FareText(itinerary: itinerary, isOpen: isOpen, onTap: onTap)
      : null;

  static String? _priceOf(Itinerary itinerary) {
    final fare = itinerary.fare;
    return fare == null || fare.amount <= 0
        ? null
        : '${fare.amount.toStringAsFixed(2)} ${fare.currency}';
  }

  @override
  Widget build(BuildContext context) {
    final price = _priceOf(itinerary) ?? 'Tickets';
    if (!itinerary.hasTicketInfo) return Text(price, style: AppText.caption);
    final accent = AppColors.accentOf(context);
    return Semantics(
      button: true,
      expanded: isOpen,
      label: 'Ticket information, $price',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          // For a finger, as far as the bar has room.
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(price, style: AppText.caption.copyWith(color: accent)),
              const SizedBox(width: 2),
              Icon(
                isOpen ? UiIcons.collapse : UiIcons.expand,
                size: 14,
                color: accent,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What stays while the rows scroll: the trip's plans, and the whole journey on
/// one line with the other ways under it; and the bar's buttons beside that once
/// the bar is gone. Where that leaves the journey too little room, it has a row
/// of its own, under the times or the plans.
class ItineraryPinned extends StatelessWidget {
  const ItineraryPinned({
    super.key,
    required this.line,
    this.branches = const [],
    this.tabs,
    this.actions,
  });

  final JourneyLine line;
  final List<LineBranch> branches;

  /// The tabs of the trip's plans, which say when each leaves and gets in;
  /// null for a trip of one, whose times stand beside the strip.
  final PlanTabs? tabs;

  /// See [ItineraryBar.actions]; null while that bar is in view.
  final Widget? actions;

  static const double _edge = JourneyMetrics.screenPadding;

  /// The bar's buttons, never more than three.
  static const double _actionsWidth = 3 * kLineTarget;

  /// The gap at the end of a row that ends in [actions], whose buttons have
  /// room of their own.
  static const double _edgeAtActions = 4;

  /// Beside the tabs, whose own text starts further in.
  static const double _edgeAtTabs = 12;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppColors.white,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (actions != null) const SizedBox(height: 4),
        LayoutBuilder(
          builder: (context, constraints) =>
              _isApart(context, constraints.maxWidth)
              ? _apart(context, constraints.maxWidth)
              : _inOneRow(context),
        ),
        Container(height: 1, color: AppColors.hairline),
      ],
    ),
  );

  /// Whether the strip leaves the row it shares with the times and [actions].
  bool _isApart(BuildContext context, double width) {
    final actions = this.actions;
    if (tabs != null && actions == null) return false;
    // As on the cards, large times stand above the bars.
    if (tabs == null && isTextLarge(context)) return true;
    final Itinerary(:startTime, :startTz, :endTime, :endTz) = line.itinerary;
    final times = tabs != null
        ? 0
        : 2 * kJourneyTimeGap +
              JourneyTime.widthIn(context, [(at: startTime, tz: startTz)]) +
              JourneyTime.widthIn(context, [(at: endTime, tz: endTz)]);
    final room =
        width -
        _edge -
        times -
        (actions == null
            ? _edge
            : kJourneyTimeGap + _actionsWidth + _edgeAtActions);
    return !_strip(isNarrow: actions != null).fitsIn(context, room);
  }

  ItineraryStrip _strip({required bool isNarrow}) => ItineraryStrip(
    line,
    branches: branches,
    isNarrow: isNarrow,
    isNamed: tabs == null,
  );

  JourneyTime _departure({double? besideBars}) => JourneyTime(
    line.itinerary.startTime,
    tz: line.itinerary.startTz,
    besideBars: besideBars,
  );

  JourneyTime _arrival({double? besideBars}) => JourneyTime(
    line.itinerary.endTime,
    tz: line.itinerary.endTz,
    isMissed: line.isOff,
    besideBars: besideBars,
  );

  /// The tabs with the open one in full and a sign of the others, or a row of
  /// their own where [actions] leave no room for that.
  bool _tabsFitBesideActions(
    BuildContext context,
    PlanTabs tabs,
    double width,
  ) => tabs.showOthersIn(
    context,
    width - _edgeAtTabs - _actionsWidth - _edgeAtActions,
  );

  /// The day, as in the bar that is gone.
  Widget _day() {
    final Itinerary(:startTime, :startTz) = line.itinerary;
    final Itinerary(:endTime, :endTz) = line.wayOn?.itinerary ?? line.itinerary;
    return Text(
      formatDateRange(startTime, endTime, startTz: startTz, endTz: endTz),
      style: TextFormats.headline.copyWith(color: AppColors.black),
    );
  }

  Widget _apart(BuildContext context, double width) {
    final tabs = this.tabs;
    final hasTabsUnder =
        tabs != null && !_tabsFitBesideActions(context, tabs, width);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            tabs == null || hasTabsUnder ? _edge : _edgeAtTabs,
            actions == null ? 8 : 0,
            actions == null ? _edge : _edgeAtActions,
            0,
          ),
          child: Row(
            children: [
              Expanded(child: hasTabsUnder ? _day() : tabs ?? _times()),
              ?actions,
            ],
          ),
        ),
        if (hasTabsUnder) _tabsAlone(tabs),
        Padding(
          padding: EdgeInsets.fromLTRB(_edge, tabs == null ? 4 : 8, _edge, 8),
          child: _strip(isNarrow: false),
        ),
      ],
    );
  }

  static Widget _tabsAlone(PlanTabs tabs) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: _edgeAtTabs),
    child: tabs,
  );

  /// Each over its end of the strip; beside [actions], which hold the one end,
  /// together as in the tabs.
  Widget _times() {
    final departure = _departure();
    final arrival = _arrival();
    if (actions == null) {
      return JourneyTimesRow(
        leading: const [],
        departure: departure,
        arrival: arrival,
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        departure,
        Text(
          '–',
          semanticsLabel: 'to',
          style: TextFormats.caption.copyWith(color: AppColors.muted),
        ),
        arrival,
      ],
    );
  }

  Widget _inOneRow(BuildContext context) {
    final bars = JourneyBarSize.of(context).height;
    final departure = _departure(besideBars: bars);
    final arrival = _arrival(besideBars: bars);
    return Column(
      children: [
        if (tabs case final tabs?) _tabsAlone(tabs),
        Padding(
          padding: EdgeInsets.fromLTRB(
            _edge,
            8,
            actions == null ? _edge : _edgeAtActions,
            8,
          ),
          child: Row(
            spacing: kJourneyTimeGap,
            children: [
              Expanded(
                child: Row(
                  spacing: kJourneyTimeGap,
                  // A zone hangs under its time, which stays with the bars.
                  crossAxisAlignment: departure.hasZone || arrival.hasZone
                      ? CrossAxisAlignment.start
                      : CrossAxisAlignment.center,
                  children: [
                    if (tabs == null) departure,
                    Expanded(child: _strip(isNarrow: actions != null)),
                    if (tabs == null) arrival,
                  ],
                ),
              ),
              ?actions,
            ],
          ),
        ),
      ],
    );
  }
}

/// How much there is to know about a journey beyond its line, counted: what
/// operators say on it, and the calories of its walks where the rider wants
/// those.
class JourneyCounts extends StatelessWidget {
  const JourneyCounts({super.key, required this.alerts, this.calories});

  final int alerts;
  final int? calories;

  @override
  Widget build(BuildContext context) {
    final calories = this.calories;
    if (alerts == 0 && calories == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Wrap(
        spacing: 16,
        runSpacing: 6,
        children: [
          if (alerts > 0)
            _count(
              UiIcons.warning,
              '$alerts ${alerts == 1 ? 'alert' : 'alerts'}',
            ),
          if (calories != null) _count(UiIcons.calories, '$calories cal'),
        ],
      ),
    );
  }

  Widget _count(IconData icon, String text) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 4,
    children: [
      Icon(icon, size: 15, color: AppColors.muted),
      Text(text, style: TextFormats.footnote.copyWith(color: AppColors.muted)),
    ],
  );
}
