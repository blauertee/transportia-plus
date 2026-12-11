import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:oktoast/oktoast.dart';
import 'package:transportia/widgets/floating_nav_bar.dart';
import 'package:transportia/widgets/validation_toast.dart';

/// Pumps a host for toasts and returns a context to show them from.
Future<BuildContext> _pumpHost(
  WidgetTester tester, {
  MediaQueryData media = const MediaQueryData(),
}) async {
  late BuildContext context;
  await tester.pumpWidget(
    MediaQuery(
      data: media,
      child: OKToast(
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(
            builder: (c) {
              context = c;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    ),
  );
  return context;
}

/// oktoast holds every toast for a day; run the clock past it so no timer
/// is left pending, and so the next test starts with no toast open.
Future<void> _letToastExpire(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 31));
  await tester.pump(const Duration(days: 2));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a warning shows the warning icon', (tester) async {
    final context = await _pumpHost(tester);
    showValidationToast(context, 'Please select a destination');
    await tester.pump();

    expect(find.text('Please select a destination'), findsOneWidget);
    expect(find.byIcon(LucideIcons.triangleAlert), findsOneWidget);
    expect(find.byIcon(LucideIcons.circleCheck), findsNothing);
    await _letToastExpire(tester);
  });

  testWidgets('a toast taken away before its time keeps no later one out', (
    tester,
  ) async {
    final context = await _pumpHost(tester);
    showValidationToast(context, 'First');
    // Gone without closing itself, as one never built is.
    dismissAllToast();
    await tester.pump(const Duration(seconds: 3));

    showValidationToast(context, 'Second');
    await tester.pump();
    expect(find.text('Second'), findsOneWidget);
    await _letToastExpire(tester);
  });

  testWidgets('a warning waits for the toast that is up', (tester) async {
    final context = await _pumpHost(tester);
    showValidationToast(context, 'First');
    await tester.pump();
    showValidationToast(context, 'Second');
    await tester.pump();
    expect(find.text('Second'), findsNothing);
    await _letToastExpire(tester);
  });

  testWidgets('a confirmation shows a tick, not the warning icon', (
    tester,
  ) async {
    final context = await _pumpHost(tester);
    showConfirmationToast(context, 'Trip saved');
    await tester.pump();

    expect(find.byIcon(LucideIcons.circleCheck), findsOneWidget);
    expect(find.byIcon(LucideIcons.triangleAlert), findsNothing);
    await _letToastExpire(tester);
  });

  testWidgets('the toast is a live region and its action can be activated '
      'from the screen reader', (tester) async {
    final semantics = tester.ensureSemantics();
    final context = await _pumpHost(tester);
    var undone = 0;
    showConfirmationToast(
      context,
      'Plan B removed',
      actionLabel: 'Undo',
      onAction: () => undone++,
    );
    // Past the fade-in, which oktoast starts 30 ms in: a fully transparent
    // toast has no semantics yet.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      tester.getSemantics(find.text('Plan B removed')),
      containsSemantics(
        label: 'Plan B removed',
        isLiveRegion: true,
        hasDismissAction: true,
      ),
    );
    final undo = find.semantics.byLabel('Undo');
    expect(undo, findsOne);
    expect(
      undo.evaluate().single.getSemanticsData().hasAction(SemanticsAction.tap),
      isTrue,
    );

    tester.semantics.tap(undo);
    await tester.pump();
    expect(undone, 1);

    await _letToastExpire(tester);
    semantics.dispose();
  });

  testWidgets('announces the message where announcements are supported', (
    tester,
  ) async {
    final context = await _pumpHost(
      tester,
      media: const MediaQueryData(supportsAnnounce: true),
    );
    showConfirmationToast(context, 'Trip saved');
    await tester.pump();

    expect(tester.takeAnnouncements().map((a) => a.message), ['Trip saved']);
    await _letToastExpire(tester);
  });

  testWidgets('leaves it to the live region where announcements are not '
      'supported', (tester) async {
    final context = await _pumpHost(tester);
    showConfirmationToast(context, 'Trip saved');
    await tester.pump();

    expect(tester.takeAnnouncements(), isEmpty);
    await _letToastExpire(tester);
  });

  group('how long a toast with an action stays up', () {
    Future<void> showUndo(WidgetTester tester, MediaQueryData media) async {
      final context = await _pumpHost(tester, media: media);
      showConfirmationToast(
        context,
        'Plan B removed',
        actionLabel: 'Undo',
        onAction: () {},
      );
      await tester.pump();
    }

    testWidgets('closes after a few seconds', (tester) async {
      await showUndo(tester, const MediaQueryData());
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.text('Plan B removed'), findsNothing);
      await _letToastExpire(tester);
    });

    testWidgets('stays long enough to swipe to its action with a screen '
        'reader on', (tester) async {
      await showUndo(tester, const MediaQueryData(accessibleNavigation: true));
      await tester.pump(const Duration(seconds: 6));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Plan B removed'), findsOneWidget);

      await tester.pump(const Duration(seconds: 25));
      await tester.pumpAndSettle();
      expect(find.text('Plan B removed'), findsNothing);
      await _letToastExpire(tester);
    });
  });

  group('stays out of the way', () {
    testWidgets('taps on the toast go through to what is under it', (
      tester,
    ) async {
      var opened = 0;
      late BuildContext context;
      await tester.pumpWidget(
        OKToast(
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Builder(
              builder: (c) {
                context = c;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => opened++,
                  child: const SizedBox.expand(),
                );
              },
            ),
          ),
        ),
      );
      var undone = 0;
      showConfirmationToast(
        context,
        'Plan B removed',
        actionLabel: 'Undo',
        onAction: () => undone++,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Plan B removed'), warnIfMissed: false);
      expect(opened, 1);
      expect(undone, 0);

      await tester.tap(find.text('Undo'));
      expect(undone, 1);
      expect(opened, 1);
      await _letToastExpire(tester);
    });

    testWidgets('shown from the foot of the screen, it sits above what '
        'showed it', (tester) async {
      late BuildContext button;
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(800, 600)),
          child: OKToast(
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Builder(
                  builder: (c) {
                    button = c;
                    return const SizedBox(height: 48, width: 200);
                  },
                ),
              ),
            ),
          ),
        ),
      );
      showConfirmationToast(button, 'Trip saved');
      await tester.pumpAndSettle();

      final toast = tester.getRect(find.text('Trip saved'));
      expect(toast.bottom, lessThanOrEqualTo(600 - 48));
      await _letToastExpire(tester);
    });

    testWidgets('shown from higher up, it sits just above the nav bar', (
      tester,
    ) async {
      final context = await _pumpHost(
        tester,
        media: const MediaQueryData(
          size: Size(800, 600),
          viewPadding: EdgeInsets.only(bottom: 20),
        ),
      );
      showConfirmationToast(context, 'Trip saved');
      await tester.pumpAndSettle();

      final navTop = 600 - 20 - FloatingNavBar.reservedHeight;
      final toast = tester.getRect(find.text('Trip saved'));
      expect(toast.bottom, lessThan(navTop));
      expect(toast.bottom, greaterThan(navTop - 60));
      await _letToastExpire(tester);
    });
  });
}
