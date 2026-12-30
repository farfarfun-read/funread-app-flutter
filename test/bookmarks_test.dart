import 'dart:convert';
import 'dart:io';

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

  testWidgets('导出书签直接选择目录，取消不写入，手动目录可保存 JSON 和 Markdown', (tester) async {
    final dir = Directory.systemTemp.createTempSync('funread-bookmarks-');
    addTearDown(() => dir.deleteSync(recursive: true));
    var done = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => BookmarksScreen(
      load: () async => [{'title': '雪山(甲)', 'entries': [bookmark]}],
      open: (_) async {}, write: (_, _) async {},
      export: (rows, format) async {
        await exportBookmarks(context, rows, format, book: const {'name': '雪山', 'author': '甲'});
        done = true;
      },
    )))));
    await tester.pumpAndSettle();
    for (final option in ['取消', '导出', '导出(MD)']) {
      done = false;
      await tester.tap(find.byTooltip('更多选项'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(option == '取消' ? '导出' : option));
      await tester.pumpAndSettle();
      expect(find.text('选择文件夹'), findsOneWidget);
      expect(find.text('系统文件夹选择器'), findsOneWidget);
      expect(find.text('自带文件夹选择器'), findsOneWidget);
      expect(find.text('保存文件'), findsNothing);
      await tester.tap(find.text('手动输入'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), dir.path);
      await tester.tap(find.text(option == '取消' ? '取消' : '确定'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 100 && !done; ++i) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      expect(done, isTrue);
      if (option == '取消') {
        expect(dir.listSync(), isEmpty);
      } else {
        final md = option == '导出(MD)';
        final file = File('${dir.path}/bookmark-雪山 甲.${md ? 'md' : 'json'}');
        expect(file.readAsStringSync(), md ? bookMarkdown('雪山', '甲', [bookmark]) : jsonEncode([bookmark]));
        await tester.pumpAndSettle();
        expect(find.text('导出成功'), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      }
    }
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

  testWidgets('目录书签只按章节名和笔记筛选，原文不参与，空白恢复全部', (tester) async {
    for (final query in ['第一', 'notes', '第_章', 'n%S', '正文', '   ']) {
      await tester.pumpWidget(MaterialApp(home: BookmarksScreen(
        singleBook: true, query: query,
        load: () async => [{...bookmark, 'content': 'Notes'}],
        open: (_) async {}, write: (_, _) async {}, export: (_, _) async {},
      )));
      await tester.pumpAndSettle();
      expect(find.text('第一章'), query == '正文' ? findsNothing : findsOneWidget);
    }
  });

  testWidgets('单书签列表从当前章前一条显示，筛选后根据命中项重新定位', (tester) async {
    final marks = [for (var i = 0; i < 60; i++) {
      ...bookmark,
      'chapterName': '卷$i',
      'chapterIndex': i,
      'bookText': i.isEven ? '' : '原文',
      'content': i % 5 == 0 ? '保留' : '',
    }];
    for (final query in ['', '保留', '无结果', '']) {
      await tester.pumpWidget(MaterialApp(home: BookmarksScreen(
        singleBook: true, currentChapter: 37, query: query, load: () async => marks,
        open: (_) async {}, write: (_, _) async {}, export: (_, _) async {},
      )));
      await tester.pumpAndSettle();
      if (query == '无结果') {
        expect(find.text('卷36'), findsNothing);
        continue;
      }
      final expected = query.isEmpty ? 36 : 35;
      expect(find.text('卷$expected').hitTestable(), findsOneWidget);
      expect(find.text('卷${expected - 1}').hitTestable(), findsNothing);
    }
  });

  testWidgets('所有书签滚入下一本后上一本的分组标题离开视口', (tester) async {
    await tester.pumpWidget(MaterialApp(home: BookmarksScreen(
      load: () async => [
        for (final name in ['雪山(甲)', '渡口(乙)'])
          {'title': name, 'entries': List.filled(20, bookmark)},
      ],
      open: (_) async {}, write: (_, _) async {}, export: (_, _) async {},
    )));
    await tester.pumpAndSettle();
    final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
    scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(find.text('雪山(甲)').hitTestable(), findsNothing);
    expect(find.text('渡口(乙)').hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(find.text('渡口(乙)')).dy,
        lessThan(tester.getBottomLeft(find.byType(AppBar)).dy + 32));
  });

  testWidgets('bookmark editing preserves the identity and supports cancellation', (tester) async {
    final handle = store();
    final writes = <(String, dynamic)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: BookmarksScreen(
          load: () async => bookmarkSections(handle),
          open: (item) async {
            writes.add(('open', item));
          },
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
    await tester.longPress(find.text('第一章'));
    await tester.pumpAndSettle();
    expect(writes.single.$1, 'open');
    writes.clear();
    for (final format in BookmarkExport.values) {
      await tester.tap(find.byTooltip('更多选项'));
      await tester.pumpAndSettle();
      final item = find.text(format.md ? '导出(MD)' : '导出');
      if (format.share) {
        await tester.longPress(item);
      } else {
        await tester.tap(item);
      }
      await tester.pumpAndSettle();
      expect(writes.single, ('export', format));
      writes.clear();
    }
    for (final action in ['取消', '确认', '删除']) {
      expect(
        tester.widget<Text>(find.text('第一章')).style?.color,
        Theme.of(tester.element(find.text('第一章'))).colorScheme.onSurfaceVariant,
      );
      await tester.tap(find.text('第一章'));
      await tester.pumpAndSettle();
      expect(find.text('备注内容'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).last, '新笔记');
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
    }
    expect(writes.map((e) => e.$1), ['save', 'delete']);
    expect(writes.first.$2, {'time': bookmark['time'], 'bookText': '正文😀', 'content': '新笔记'});
  });
}
