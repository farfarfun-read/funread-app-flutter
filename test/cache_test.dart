import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_offline.dart';

void main() {
  testWidgets('offline manager uses shelf groups and previews a local batch without downloading', (tester) async {
    final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('cache-')))!;
    addTearDown(() => root.delete(recursive: true));
    final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
    addTearDown(db.close);
    final url = await tester.runAsync(() => importPrivateBook(db, root, '雪国.txt', (path) async {
      await File(path).writeAsString('第一章\n雪。');
    }));
    String? opened;
    await tester.pumpWidget(MaterialApp(home: CacheScreen(
      db: db, group: -100, sort: 0, groups: const [
        {'groupId': -1, 'groupName': '全部'}, {'groupId': -3, 'groupName': '有声书'},
      ],
      open: (book) async { opened = book['bookUrl']; },
      refresh: (_) async => fail('must not update local books'),
    )));
    Future<void> wait(String text) async {
      for (var i = 0; i < 100 && find.text(text).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      expect(find.text(text), findsOneWidget);
    }
    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    await wait('雪国');
    await tap(find.text('雪国'));
    expect(opened, url);
    await tap(find.byTooltip('批量下载或导出'));
    expect(find.text('下载全部'), findsNothing);
    expect(find.text('上传全部 EPUB 到 WebDAV'), findsOneWidget);
    await tap(find.text('导出全部 EPUB'));
    expect(find.text('导出 EPUB · 1 本'), findsOneWidget);
    await tap(find.text('取消'));
    await tap(find.byTooltip('分组'));
    await tester.tap(find.text('有声书'));
    await tester.pump(const Duration(milliseconds: 500));
    await wait('此分组没有可缓存的书籍');
  });
}
