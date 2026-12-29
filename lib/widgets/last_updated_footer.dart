import 'package:flutter/widgets.dart';

import '../theme/app_colors.dart';
import '../theme/text_formats.dart';

/// Small "Updated Xm ago" label shown on screens that support
/// pull-to-refresh. Renders nothing until [lastUpdated] is set.
///
/// By default it's centered with vertical padding, meant for the bottom of
/// a scrollable list. Pass [compact] to get a bare inline label instead,
/// for placing somewhere always visible (e.g. next to a fixed header) so
/// the user doesn't have to scroll to confirm a refresh happened.
class LastUpdatedFooter extends StatelessWidget {
  const LastUpdatedFooter({
    super.key,
    required this.lastUpdated,
    this.compact = false,
    this.now,
  });

  final DateTime? lastUpdated;
  final bool compact;

  /// The clock, for tests; the real one otherwise.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final lastUpdated = this.lastUpdated;
    if (lastUpdated == null) return const SizedBox.shrink();
    final text = Text(
      'Updated ${_formatAgo(lastUpdated)}',
      style: TextFormats.caption.copyWith(color: AppColors.faint),
    );
    if (compact) return text;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(child: text),
    );
  }

  String _formatAgo(DateTime time) {
    final diff = (now ?? DateTime.now()).difference(time);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }
}
