import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/navigation/tabs.dart';

class _Page extends StatelessWidget with Screen<Never> {
  const _Page(this.name);

  final String name;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFFFFFFFF),
    child: Center(child: Text(name)),
  );
}

void main() {
  testWidgets('open screens close before the tab hears the request', (
    tester,
  ) async {
    final heard = <TabRequest>[];
    late BuildContext tabs;
    await tester.pumpWidget(
      CupertinoApp(
        home: TabHost(
          // As the routing tab does for an empty field: answers by opening
          // a screen of its own, which must not be closed with the others.
          onRequest: (request) {
            heard.add(request);
            tabs.open(const _Page('Search'));
          },
          child: Builder(
            builder: (context) {
              tabs = context;
              return const Text('Tabs');
            },
          ),
        ),
      ),
    );
    tabs.open(const _Page('Results'));
    await tester.pumpAndSettle();
    tester.element(find.text('Results')).open(const _Page('Itinerary'));
    await tester.pumpAndSettle();

    tester.element(find.text('Itinerary')).goToTab(const OpenSettings());
    await tester.pumpAndSettle();

    expect(heard.single, isA<OpenSettings>());
    expect(find.text('Search'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Tabs'), findsOneWidget);
  });

  testWidgets('with no tabs there, it only closes what is open', (
    tester,
  ) async {
    await tester.pumpWidget(const CupertinoApp(home: Text('Welcome')));
    tester.element(find.text('Welcome')).open(const _Page('Results'));
    await tester.pumpAndSettle();

    tester.element(find.text('Results')).goToTab(const OpenSettings());
    await tester.pumpAndSettle();

    expect(find.text('Welcome'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
