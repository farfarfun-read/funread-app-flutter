import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/main_navigation.dart';

void main() {
  testWidgets('profile stays selected when optional tabs change', (tester) async {
    final controller = PageController();
    addTearDown(controller.dispose);
    Future<void> show(List<String> names) async {
      await tester.pumpWidget(MaterialApp(
        home: MainNavigation(
          controller: controller,
          loading: false,
          accent: Colors.indigo,
          reselect: (_) {},
          up: () {},
          inFolder: false,
          pages: [for (final name in names) Center(child: Text('$name内容'))],
          tabs: [for (final name in names) BottomNavigationBarItem(icon: const Icon(Icons.book), label: name)],
        ),
      ));
      await tester.pumpAndSettle();
    }

    await show(['书架', '发现', '订阅', '我的']);
    await tester.tap(find.bySemanticsLabel('我的'));
    await tester.pumpAndSettle();
    for (final optional in [['订阅'], <String>[], ['发现'], ['发现', '订阅']]) {
      await show(['书架', ...optional, '我的']);
      expect(controller.page, optional.length + 1);
      expect(tester.getSize(find.bySemanticsLabel('我的')).height, 50);
      expect(find.text('我的'), findsNothing);
      expect(find.text('我的内容'), findsOneWidget);
    }
  });

  testWidgets('swipes, repeated shelf tap, retained search and back in a folder', (tester) async {
    final pages = PageController();
    final search = TextEditingController();
    addTearDown(pages.dispose);
    addTearDown(search.dispose);
    final events = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: MainNavigation(
          controller: pages,
          loading: true,
          accent: Colors.indigo,
          reselect: (index) => events.add('tab$index'),
          up: () => events.add('up'),
          inFolder: true,
          pages: [
            const Center(child: Text('书架内容')),
            const Center(child: Text('发现内容')),
            Center(child: TextField(controller: search)),
            const Center(child: Text('我的内容')),
          ],
          tabs: [
            for (final name in ['书架', '发现', '订阅', '我的'])
              BottomNavigationBarItem(icon: const Icon(Icons.book), label: name),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('书架'));
    await tester.pump(const Duration(milliseconds: 90));
    expect(events, isEmpty);
    await tester.tap(find.bySemanticsLabel('书架'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.bySemanticsLabel('发现'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.bySemanticsLabel('发现'));
    await tester.pump(const Duration(milliseconds: 90));
    await tester.tap(find.bySemanticsLabel('发现'));
    await tester.pump();
    expect(events, ['tab0', 'tab1']);
    await tester.tap(find.bySemanticsLabel('订阅'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField), '读报');
    await tester.dragFrom(const Offset(700, 100), const Offset(-600, 0));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('我的内容'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('订阅'));
    await tester.pump();
    expect(find.text('读报'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('书架内容'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(events, ['tab0', 'tab1', 'up']);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
