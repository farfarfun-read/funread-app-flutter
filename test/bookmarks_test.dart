import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/bookmarks.dart';
import 'package:funread_app_flutter/api.dart';

import 'store.dart';

void main() {
  final bookmark = {
    'time': 1730000000123, 'bookName': '雪山', 'bookAuthor': '甲',
    'chapterName': '第一章', 'chapterIndex': 4, 'chapterPos': 5,
    'bookText': '正文😀', 'content': '笔记',
  };
  int store() => testStore('bookmarks', [[
    bookmark['time'], bookmark['bookName'], bookmark['bookAuthor'], bookmark['chapterIndex'],
    bookmark['chapterPos'], bookmark['chapterName'], bookmark['bookText'], bookmark['content'],
  ]]);
  test('bookmark sections and markdown go through Rust', () {
    final data = jsonEncode([bookmark]);
    expect(bookmarkSections(store()).single['entries'].single, bookmark);
    expect(bookmarkMarkdown(data),
        '## 雪山 甲\n\n#### 第一章\n\n###### 原文\n 正文😀\n\n###### 摘要\n 笔记\n\n');
    expect(bookmarkSections(testStore('bookmarks', [])), isEmpty);
    expect(bookmarkMarkdown('[]'), '');
    expect(() => bookmarkSections(-1), throwsFormatException);
  });

  testWidgets('reader saves a new bookmark without allowing deletion', (tester) async {
    const channel = MethodChannel('funread/bookmarkEditor');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          ...bookmark, 'canDelete': false, 'primary': 0xff004400, 'background': 0xffffffff,
          'labels': {'bookmark': '书签', 'content': '内容', 'note': '备注',
            'delete': '删除', 'ok': '确认', 'cancel': '取消'},
        };
      }
      calls.add(call);
      if (calls.length == 1) throw PlatformException(code: '写入失败');
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: BookmarkEditorPanel()));
    await tester.pumpAndSettle();
    expect(find.text('删除'), findsNothing);
    await tester.enterText(find.byType(TextFormField).first, '甲😀乙');
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(find.text('写入失败'), findsOneWidget);
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(calls.map((call) => call.method), ['save', 'save']);
    expect(calls.last.arguments, {'time': bookmark['time'], 'bookText': '甲😀乙', 'content': '笔记'});
  });

  testWidgets('bookmarks in the chapter list open on tap and edit on long press', (tester) async {
    const channel = MethodChannel('funread/chapterBookmarks');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'primary': 0xff439991, 'secondary': 0xff666666,
          'labels': {
            'bookmark': '书签', 'content': '内容', 'note': '备注',
            'ok': '确认', 'cancel': '取消', 'delete': '删除',
          },
        };
      }
      if (call.method == 'ready') return {'items': [bookmark], 'start': 0};
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: BookmarksScreen(singleBook: true)));
    await tester.pumpAndSettle();
    expect(find.text('雪山(甲)'), findsNothing);
    await tester.tap(find.text('正文😀'));
    expect(calls.single.method, 'open');
    expect(calls.single.arguments, bookmark['time']);
    await tester.longPress(find.text('笔记'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'delete');
    expect(calls.last.arguments['time'], bookmark['time']);
    await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(
      const MethodCall('list', {'items': [], 'start': 0})), null);
    await tester.pumpAndSettle();
    expect(find.text('第一章'), findsNothing);
  });

  testWidgets('bookmark editing preserves the identity and supports cancellation', (tester) async {
    final handle = store();
    const channel = MethodChannel('funread/bookmarks');
    final messenger = tester.binding.defaultBinaryMessenger;
    final writes = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'primary': 0xff439991,
          'text': 0xff222222, 'secondary': 0xff666666, 'accent': 0xff454545,
          'labels': {
            'title': '所有书签', 'bookmark': '书签', 'content': '内容', 'note': '备注',
            'ok': '确认', 'cancel': '取消', 'delete': '删除',
            'markdown': '导出(MD)', 'export': '导出',
          },
        };
      }
      if (call.method == 'store') return handle;
      writes.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(const MaterialApp(home: BookmarksScreen()));
    await tester.pump();
    for (var i = 0; i < 100 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('雪山(甲)'), findsOneWidget);
    for (final format in {'导出': false, '导出(MD)': true}.entries) {
      await tester.tap(find.byType(PopupMenuButton<bool>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(format.key));
      await tester.pumpAndSettle();
      expect(writes.single.method, 'export');
      expect(writes.single.arguments, format.value);
      writes.clear();
    }
    for (final action in ['取消','确认','删除']) {
      expect(tester.widget<Text>(find.text('第一章')).style?.color, const Color(0xff666666));
      await tester.tap(find.text('第一章'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).last, '新笔记');
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
    }
    expect(writes.map((e) => e.method), ['save','delete']);
    expect(writes.first.arguments, {
      'time': bookmark['time'], 'bookText': '正文😀', 'content': '新笔记',
    });
  });
}
