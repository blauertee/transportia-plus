import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/widgets/overlay_dialog.dart';

import '../support/app_shell.dart';

/// A dialog with [blocks] paragraphs in its body, Cancel / Save under them,
/// and a removal under those.
Widget _dialog(List<String> taps, {int blocks = 1}) => OverlayDialogCard(
  header: const OverlayDialogHeader(
    icon: LucideIcons.pen,
    title: 'Edit favourite',
    subtitle: 'Alexanderplatz',
  ),
  body: [for (var i = 0; i < blocks; i++) OverlayDialogText('Paragraph $i')],
  actions: OverlayDialogActions(
    onCancel: () => taps.add('cancel'),
    onConfirm: () => taps.add('save'),
  ),
  destructive: OverlayDestructiveAction(
    label: 'Remove favourite',
    onTap: () => taps.add('remove'),
  ),
);

/// Pumps a screen and opens [dialog] over it as the app does.
Future<void> _open(
  WidgetTester tester,
  Widget dialog, {
  Size size = const Size(400, 860),
}) async {
  await pumpInAppShell(tester, const SizedBox.expand(), size: size);
  tester
      .element(find.byType(SizedBox).first)
      .openDialog<void>(label: 'Edit favourite', builder: (_) => dialog);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a tap outside the card closes the dialog; one on it does not', (
    tester,
  ) async {
    await _open(tester, _dialog([]));
    await tester.tap(find.text('Paragraph 0'));
    await tester.pumpAndSettle();
    expect(find.byType(OverlayDialogCard), findsOne);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.byType(OverlayDialogCard), findsNothing);
  });

  testWidgets('every part answers its own tap', (tester) async {
    final taps = <String>[];
    await _open(tester, _dialog(taps));
    await tester.tap(find.text('Cancel'));
    await tester.tap(find.text('Save'));
    await tester.tap(find.text('Remove favourite'));
    expect(taps, ['cancel', 'save', 'remove']);
  });

  testWidgets('a body taller than the screen scrolls, and the buttons stay '
      'in view', (tester) async {
    final taps = <String>[];
    await _open(tester, _dialog(taps, blocks: 40), size: const Size(360, 640));
    expect(tester.takeException(), isNull);
    expect(find.text('Edit favourite').hitTestable(), findsOne);
    await tester.tap(find.text('Save'));
    await tester.tap(find.text('Remove favourite'));
    expect(taps, ['save', 'remove']);
  });

  testWidgets('large text stacks the buttons, the confirm on top', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _open(tester, _dialog([]));
    final save = tester.getCenter(find.text('Save'));
    final cancel = tester.getCenter(find.text('Cancel'));
    expect(save.dx, cancel.dx);
    expect(save.dy, lessThan(cancel.dy));
  });

  testWidgets('normal text keeps the buttons side by side, Cancel first', (
    tester,
  ) async {
    await _open(tester, _dialog([]));
    final save = tester.getCenter(find.text('Save'));
    final cancel = tester.getCenter(find.text('Cancel'));
    expect(save.dy, cancel.dy);
    expect(cancel.dx, lessThan(save.dx));
  });
}
