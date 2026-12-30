import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/utils/app_icons.dart';
import 'package:transportia/utils/favorite_icons.dart';
import 'package:transportia/widgets/icon_picker.dart';
import 'package:transportia/widgets/name_icon_dialog.dart';

import '../support/app_shell.dart';

Finder _tile(String name) => find.byWidgetPredicate(
  (w) => w is IconTile && w.icon == AppIcons.resolve(name),
);

/// Opens the dialog; what it answers with ends up in the list.
Future<List<NameIconEdit>> _pump(
  WidgetTester tester, {
  String iconName = 'lucide:car',
  String? deleteLabel,
  List<String> suggestions = const ['lucide:car', 'lucide:key-round'],
}) async {
  final answers = <NameIconEdit>[];
  await pumpInAppShell(tester, const SizedBox.expand());
  unawaited(
    tester
        .element(find.byType(SizedBox).first)
        .open(
          NameIconDialog(
            title: 'Edit section',
            name: 'Shared car',
            iconName: iconName,
            suggestions: suggestions,
            pickerTitle: 'Section icon',
            deleteLabel: deleteLabel,
          ),
        )
        .then((edit) {
          if (edit != null) answers.add(edit);
        }),
  );
  await tester.pumpAndSettle();
  return answers;
}

void main() {
  testWidgets('offers the suggestions, the current icon picked', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('Edit section'), findsOneWidget);
    expect(tester.widget<IconTile>(_tile('lucide:car')).selected, isTrue);
    expect(tester.widget<IconTile>(_tile('lucide:key-round')).selected, false);
  });

  testWidgets('shows the current icon even when it is no suggestion', (
    tester,
  ) async {
    // An old favourite's name, shown under the name it will be saved as.
    await _pump(tester, iconName: 'home');
    expect(tester.widget<IconTile>(_tile('lucide:house')).selected, isTrue);
  });

  testWidgets('saves the trimmed name and the icon picked', (tester) async {
    final saved = await _pump(tester);
    await tester.enterText(find.byType(EditableText), '  Car share  ');
    await tester.tap(_tile('lucide:key-round'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final edit = saved.single as NameIconSaved;
    expect(edit.name, 'Car share');
    expect(edit.iconName, 'lucide:key-round');
  });

  testWidgets('All icons opens the full picker, and its pick sticks', (
    tester,
  ) async {
    final saved = await _pump(tester);
    await tester.tap(find.text('All icons'));
    await tester.pumpAndSettle();
    expect(find.text('Section icon'), findsOneWidget);

    await tester.enterText(find.byType(EditableText).last, 'truck');
    await tester.pump();
    await tester.tap(_tile('lucide:truck').first);
    await tester.tap(find.text('Use icon'));
    await tester.pumpAndSettle();

    expect(tester.widget<IconTile>(_tile('lucide:truck')).selected, isTrue);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect((saved.single as NameIconSaved).iconName, 'lucide:truck');
  });

  testWidgets('reads the icons out by their names', (tester) async {
    await _pump(tester);
    expect(find.bySemanticsLabel('Car'), findsOne);
    expect(find.bySemanticsLabel('Key round'), findsOne);
  });

  testWidgets('reads each icon for a saved place out by a name of its own, and '
      'which one is picked', (tester) async {
    await _pump(tester, iconName: 'home', suggestions: favoriteIconSuggestions);
    final tiles = find.byType(IconTile);
    final names = <String>{};
    for (var i = 0; i < favoriteIconSuggestions.length; i++) {
      final node = tester.getSemantics(tiles.at(i));
      expect(
        node,
        matchesSemantics(
          label: node.label,
          isButton: true,
          hasSelectedState: true,
          isSelected: node.label == 'House',
          hasTapAction: true,
        ),
      );
      names.add(node.label);
    }
    expect(tiles, findsNWidgets(favoriteIconSuggestions.length));
    expect(names, hasLength(favoriteIconSuggestions.length));
    expect(names, contains('House'));
    expect(find.bySemanticsLabel(RegExp('lucide')), findsNothing);
  });

  testWidgets('offers no removal unless asked to', (tester) async {
    await _pump(tester);
    expect(find.text('Remove favourite'), findsNothing);
  });

  testWidgets('removes when asked to offer it', (tester) async {
    final answers = await _pump(tester, deleteLabel: 'Remove favourite');
    await tester.tap(find.text('Remove favourite'));
    await tester.pumpAndSettle();
    expect(answers.single, isA<NameIconRemoved>());
  });
}
