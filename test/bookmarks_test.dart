import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/bookmarks.dart';
import 'package:funread_app_flutter/api.dart';

import 'store.dart';

void main() {
  final bookmark = {
    'time': 1730000000123,
    'bookName': '雪山',
    'bookAuthor': '甲',
    'chapterName': '第一章',
    'chapterIndex': 4,
    'chapterPos': 5,
    'bookText': '正文😀',
    'content': '笔记',
  };
  int store() => testStore('bookmarks', [
    [
      bookmark['time'],
      bookmark['bookName'],
      bookmark['bookAuthor'],
      bookmark['chapterIndex'],
      bookmark['chapterPos'],
      bookmark['chapterName'],
      bookmark['bookText'],
      bookmark['content'],
    ],
  ]);
  test('bookmark sections and markdown go through Rust', () {
    final data = jsonEncode([bookmark]);
    expect(bookmarkSections(store()).single['entries'].single, bookmark);
    expect(bookmarkMarkdown(data), '## 雪山 甲\n\n#### 第一章\n\n###### 原文\n 正文😀\n\n###### 摘要\n 笔记\n\n');
    expect(bookmarkSections(testStore('bookmarks', [])), isEmpty);
    expect(bookmarkMarkdown('[]'), '');
    expect(bookMarkdown('雪山', '', []), '## 雪山 \n\n');
    expect(bookMarkdown('雪山', '甲', [bookmark]), bookmarkMarkdown(data));
    expect(() => bookmarkSections(-1), throwsFormatException);
  });

  test('书签文件名区分全库和单书，过滤书名中的路径分隔符', () {
    final now = DateTime(2026, 12, 29, 1, 2, 3);
    expect(bookmarkFilename(null, false, now), 'bookmark-261229010203.json');
    expect(bookmarkFilename({'name': '雪/山', 'author': '甲'}, true, now), 'bookmark-雪_山 甲.md');
  });

  testWidgets('reader saves a new bookmark without allowing deletion', (tester) async {
    final calls = <(String, Map)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: BookmarkEditorPanel(
          item: {...bookmark, 'canDelete': false},
          write: (action, data) async {
            calls.add((action, data));
            if (calls.length == 1) throw '写入失败';
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('删除'), findsNothing);
    await tester.enterText(find.byType(TextFormField).first, '甲😀乙');
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(find.text('写入失败'), findsOneWidget);
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(calls.map((call) => call.$1), ['save', 'save']);
    expect(calls.last.$2, {'time': bookmark['time'], 'bookText': '甲😀乙', 'content': '笔记'});
  });

  testWidgets('bookmarks in the chapter list open on tap and edit on long press', (tester) async {
    final calls = <(String, Map)>[];
    final marks = [bookmark];
    await tester.pumpWidget(
      MaterialApp(
        home: BookmarksScreen(
          singleBook: true,
          load: () async => marks,
          open: (item) async {
            calls.add(('open', item));
          },
          write: (action, row) async {
            calls.add((action, row));
            marks.clear();
          },
          export: (_, _) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('雪山(甲)'), findsNothing);
    await tester.tap(find.text('正文😀'));
    expect(calls.single, ('open', bookmark));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('笔记'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(calls.last.$1, 'delete');
    expect(calls.last.$2['time'], bookmark['time']);
    expect(find.text('第一章'), findsNothing);
  });

  testWidgets('bookmark editing preserves the identity and supports cancellation', (tester) async {
    final handle = store();
    final writes = <(String, dynamic)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: BookmarksScreen(
          load: () async => bookmarkSections(handle),
          open: (_) async {},
          write: (action, data) async {
            writes.add((action, data));
          },
          export: (rows, md) async {
            expect(rows.single, bookmark);
            writes.add(('export', md));
          },
        ),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 100 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('雪山(甲)'), findsOneWidget);
    for (final format in {'导出 JSON': false, '导出 Markdown': true}.entries) {
      await tester.tap(find.byType(PopupMenuButton<bool>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(format.key));
      await tester.pumpAndSettle();
      expect(writes.single.$1, 'export');
      expect(writes.single.$2, format.value);
      writes.clear();
    }
    for (final action in ['取消', '确认', '删除']) {
      expect(
        tester.widget<Text>(find.text('第一章')).style?.color,
        Theme.of(tester.element(find.text('第一章'))).colorScheme.onSurfaceVariant,
      );
      await tester.tap(find.byTooltip('编辑书签'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).last, '新笔记');
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
    }
    expect(writes.map((e) => e.$1), ['save', 'delete']);
    expect(writes.first.$2, {'time': bookmark['time'], 'bookText': '正文😀', 'content': '新笔记'});
  });
}
