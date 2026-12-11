import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:share_plus/share_plus.dart';

import '../navigation/routes.dart';
import '../services/logcat_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../utils/app_log.dart';
import '../utils/log_span.dart';
import '../widgets/custom_app_bar.dart';
import '../widgets/empty_state.dart';
import '../widgets/warning_notice.dart';

/// What the app wrote to logcat, shown before it is copied or shared: the
/// lines can hold searched places and coordinates.
class AppLogsScreen extends StatefulWidget with Screen<Never> {
  const AppLogsScreen({
    super.key,
    this.readLogs = LogcatService.read,
    this.now,
  });

  /// Where the lines come from; replaced in tests and drafts.
  final Future<List<String>> Function() readLogs;

  /// The clock the span is told against; the device's when null.
  final DateTime? now;

  @override
  State<AppLogsScreen> createState() => _AppLogsScreenState();
}

class _AppLogsScreenState extends State<AppLogsScreen> {
  static const Duration _copiedFor = Duration(seconds: 2);

  late Future<List<String>> _lines = _read();
  bool _copied = false;

  Future<List<String>> _read() async {
    try {
      return await widget.readLogs();
    } catch (e, stackTrace) {
      AppLog.warning(
        'AppLogs',
        'Could not read logcat',
        error: e,
        stackTrace: stackTrace,
      );
      return const [];
    }
  }

  Future<void> _copy(List<String> lines) async {
    await Clipboard.setData(ClipboardData(text: lines.join('\n')));
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(_copiedFor);
    if (mounted) setState(() => _copied = false);
  }

  void _share(List<String> lines) {
    SharePlus.instance.share(
      ShareParams(text: lines.join('\n'), subject: 'Transportia+ logs'),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.white,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CustomAppBar(
              title: 'Runtime logs',
              trailing: _RefreshButton(
                onPressed: () => setState(() => _lines = _read()),
              ),
            ),
            Expanded(
              child: FutureBuilder<List<String>>(
                future: _lines,
                builder: (context, snapshot) {
                  final lines = snapshot.data;
                  if (lines == null) return const SizedBox.shrink();
                  if (lines.isEmpty) return const _NoLogs();
                  return _body(lines);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(List<String> lines) {
    final now = widget.now ?? DateTime.now();
    final span = LogSpan.of(lines, now: now);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                span?.describe(now: now) ?? '${lines.length} lines',
                style: AppText.bodyStrong,
              ),
              const SizedBox(height: 4),
              Text(
                'The phone keeps only a few minutes of logs. Make the '
                'problem happen again, then copy the logs right away.',
                style: AppText.bodyFaint,
              ),
              const SizedBox(height: 12),
              const WarningNotice(
                icon: LucideIcons.eye,
                body:
                    'Logs can contain places you searched and coordinates. '
                    'Read them before you share them.',
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _ActionButton(
                      icon: _copied ? LucideIcons.check : LucideIcons.copy,
                      label: _copied ? 'Copied' : 'Copy',
                      filled: true,
                      onPressed: () => _copy(lines),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _ActionButton(
                      icon: LucideIcons.share2,
                      label: 'Share',
                      filled: false,
                      onPressed: () => _share(lines),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Expanded(child: _LogLines(lines: lines)),
      ],
    );
  }
}

/// The lines, newest at the bottom and in view first, as logcat reads.
class _LogLines extends StatelessWidget {
  const _LogLines({required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: 11,
      fontFamily: 'monospace',
      height: 1.3,
      color: AppColors.black.withValues(alpha: 0.75),
    );
    return Container(
      color: AppColors.black.withValues(alpha: 0.03),
      child: ListView.builder(
        reverse: true,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        itemCount: lines.length,
        itemBuilder: (context, i) =>
            Text(lines[lines.length - 1 - i], style: style),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.filled,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final bool filled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final foreground = filled ? AppColors.solidWhite : accent;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 13),
          decoration: BoxDecoration(
            color: filled ? accent : null,
            border: filled ? null : Border.all(color: accent),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: foreground),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RefreshButton extends StatelessWidget {
  const _RefreshButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Read the logs again',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(
            LucideIcons.refreshCw,
            size: 20,
            color: AppColors.accentOf(context),
          ),
        ),
      ),
    );
  }
}

class _NoLogs extends StatelessWidget {
  const _NoLogs();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: EmptyState(
        padding: const EdgeInsets.all(32),
        icon: Icon(
          LucideIcons.scrollText,
          size: 40,
          color: AppColors.black.withValues(alpha: 0.25),
        ),
        title: 'No logs',
        subtitle:
            'The phone holds no lines from the app right now. Make the '
            'problem happen again, then come back.',
      ),
    );
  }
}
