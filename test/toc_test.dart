import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/toc.dart';

void main() {
  testWidgets('the table of contents scopes searches, rule settings and exports to the active tab', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const toc = MethodChannel('funread/toc');
    const chapters = MethodChannel('funread/chapters');
    const bookmarks = MethodChannel('funread/chapterBookmarks');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    final config = {
      'primary': 0xff003322, 'background': 0xffffffff, 'bar': 0xffffffff, 'accent': 0xff003322,
      'secondary': 0xff404040, 'text': 0xff111111,
      'labels': {for (final key in ['chapters', 'bookmarks', 'search', 'clear', 'more', 'rule', 'split',
        'reverse', 'replace', 'words', 'export', 'markdown', 'log', 'top', 'bottom']) key: key},
    };
    messenger.setMockMethodCallHandler(toc, (call) async {
      if (call.method == 'config') return config;
      if (call.method != 'ready') calls.add(call);
      return {'localTxt': true, 'split': true, 'words': false, 'replace': false};
    });
    messenger.setMockMethodCallHandler(chapters, (call) async {
      if (call.method == 'config') return config;
      return {'generation': 1, 'current': 1, 'start': 0, 'meta': [], 'label': 'Part 2(2/3)', 'words': false};
    });
    messenger.setMockMethodCallHandler(bookmarks, (call) async {
      if (call.method == 'config') return config;
      return {'start': 0, 'items': [
        {'chapterName': 'Part 2', 'bookText': '', 'content': 'Test note', 'time': 1234},
      ]};
    });
    addTearDown(() {
      for (final channel in [toc, chapters, bookmarks]) {
        messenger.setMockMethodCallHandler(channel, null);
      }
    });
    await tester.pumpWidget(const MaterialApp(home: TocScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Part 2(2/3)'), findsOneWidget);
    await tester.tap(find.byTooltip('more'));
    await tester.pumpAndSettle();
    expect(find.text('rule'), findsOneWidget);
    expect(find.text('markdown'), findsNothing);
    expect(tester.widget<CheckedPopupMenuItem<String>>(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'split')).checked, isTrue);
    await tester.tap(find.text('reverse'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'reverse');
    for (final bookmark in [false, true]) {
      if (bookmark) {
        await tester.tap(find.text('bookmarks'));
        await tester.pumpAndSettle();
        expect(find.text('Test note'), findsOneWidget);
      }
      await tester.tap(find.byTooltip('search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '雪');
      expect(calls.last.arguments, {'query': '雪', 'bookmarks': bookmark});
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(calls.last.arguments, {'query': '', 'bookmarks': bookmark});
    }
    await tester.tap(find.byTooltip('more'));
    await tester.pumpAndSettle();
    expect(find.text('rule'), findsNothing);
    expect(find.text('reverse'), findsNothing);
    await tester.tap(find.text('markdown'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'markdown');
  });
}
