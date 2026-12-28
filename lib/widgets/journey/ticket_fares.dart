import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/itinerary.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../theme/text_formats.dart';
import '../../utils/color_utils.dart';
import '../../utils/log_caught.dart';
import '../pressable_highlight.dart';
import '../route_badge_pill.dart';

const String _kLog = 'TicketFares';

/// The fares the planner gave for a journey, each with what it is valid
/// for and where to buy it.
class TicketFares extends StatefulWidget {
  final List<FareLegInfo> ticketInfo;

  const TicketFares({super.key, required this.ticketInfo});

  @override
  State<TicketFares> createState() => _TicketFaresState();
}

class _TicketFaresState extends State<TicketFares> {
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: widget.ticketInfo.map(_buildFareLegOptions).toList(),
    );
  }

  Widget _buildFareLegOptions(FareLegInfo legInfo) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (legInfo.routeBadges.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                runSpacing: 4,
                children: [
                  Text(
                    'Valid for',
                    style: TextFormats.caption.copyWith(color: AppColors.faint),
                  ),
                  ...legInfo.routeBadges.map(_buildRouteBadge),
                ],
              ),
            ),
          ...legInfo.options.map(_buildFareOption),
          if (legInfo.ticketUrl != null || legInfo.fareUrl != null)
            _buildFareLink(legInfo),
        ],
      ),
    );
  }

  /// A direct ticket-purchase link where the agency gives one, and its
  /// general fare page otherwise; never both.
  Widget _buildFareLink(FareLegInfo legInfo) {
    final isTicketLink = legInfo.ticketUrl != null;
    final url = legInfo.ticketUrl ?? legInfo.fareUrl!;
    final accent = AppColors.accentOf(context);
    // Under the prices it buys, on their right edge. The highlight pads its
    // text by 10, so the row is nudged out by that much for the text itself
    // to line up.
    return Align(
      alignment: Alignment.centerRight,
      child: Transform.translate(
        offset: const Offset(10, 0),
        child: PressableHighlight(
          onPressed: () => unawaited(_openFareUrl(url)),
          borderRadius: BorderRadius.circular(8),
          enableHaptics: false,
          child: Text(
            isTicketLink ? 'Buy tickets' : 'More info',
            style: TextFormats.footnote.copyWith(color: accent),
          ),
        ),
      ),
    );
  }

  Future<void> _openFareUrl(String url) async {
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e, stack) {
      // A link that will not open has nothing to fall back to.
      logCaught(e, stack, name: _kLog, context: 'opening a link');
    }
  }

  Widget _buildRouteBadge(RouteBadge badge) {
    final routeColor = lineColor(badge.routeColor);
    return RouteBadgePill(
      label: badge.name,
      background: routeColor ?? AppColors.accentOf(context),
      foreground: routeColor == null
          ? AppColors.onFill
          : onLineColor(routeColor, badge.routeTextColor),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
    );
  }

  Widget _buildFareOption(FareOption option) {
    final label = option.products.map((p) => p.name).join(' + ');
    final price = option.products
        .map((p) => '${p.amount.toStringAsFixed(2)} ${p.currency}')
        .join(' + ');
    final media = option.products
        .map((p) => p.fareMediaName)
        .whereType<String>()
        .where((m) => m.isNotEmpty)
        .toSet()
        .join(', ');

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextFormats.body.copyWith(
                    color: AppColors.black.withValues(alpha: 0.8),
                  ),
                ),
                if (media.isNotEmpty) Text(media, style: AppText.caption),
              ],
            ),
          ),
          Text(price, style: AppText.body),
        ],
      ),
    );
  }
}
