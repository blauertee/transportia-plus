import 'package:flutter/widgets.dart';
import 'package:transportia/navigation/routes.dart';

/// [child] as a screen, for a widget that has to be opened to work: one
/// that reads the task its screen is part of, say.
class HostScreen extends StatelessWidget with Screen<Never> {
  const HostScreen({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// [child] as a dialog.
class HostDialog extends StatelessWidget with Dialog<Never> {
  const HostDialog({super.key, required this.child});

  final Widget child;

  @override
  String get routeLabel => 'Test dialog';

  @override
  Widget build(BuildContext context) => child;
}
