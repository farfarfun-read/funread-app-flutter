import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/toc.dart';

void main() {
  testWidgets('the table of contents scopes searches, sorting and exports to the active tab', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    bool? markdown;
    await tester.pumpWidget(
      MaterialApp(
        home: TocScreen(
          entries: [
            for (var i = 1; i <= 3; i++) {'title': 'Part $i', 'index': i - 1},
          ],
          index: 1,
          load: () async => [
            {
              'chapterName': 'Part 2',
              'bookText': '',
              'content': 'Test note',
              'time': 1234,
              'chapterIndex': 1,
              'chapterPos': 0,
            },
          ],
          write: (_, _) async {},
          export: (rows, value) async {
            markdown = value;
            expect(rows.single['time'], 1234);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Part 2(2/3)'), findsOneWidget);
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.text('导出 Markdown'), findsNothing);
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<String>, '倒序'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Part 3')).dy, lessThan(tester.getTopLeft(find.text('Part 1')).dy));
    for (final marks in [false, true]) {
      if (marks) {
        await tester.tap(find.text('书签'));
        await tester.pumpAndSettle();
        expect(find.text('Test note'), findsOneWidget);
      }
      await tester.tap(find.byTooltip('搜索'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '雪');
      await tester.pumpAndSettle();
      expect(find.text(marks ? 'Test note' : 'Part 1'), findsNothing);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text(marks ? 'Test note' : 'Part 1'), findsOneWidget);
    }
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.text('倒序'), findsNothing);
    await tester.tap(find.text('导出 Markdown'));
    await tester.pumpAndSettle();
    expect(markdown, isTrue);
  });
}
