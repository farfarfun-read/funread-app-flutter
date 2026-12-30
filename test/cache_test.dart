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
    final settings = <String, Object>{};
    await tester.pumpWidget(MaterialApp(home: CacheScreen(
      db: db, group: -100, sort: 0, groups: const [
        {'groupId': -1, 'groupName': '全部'}, {'groupId': -3, 'groupName': '有声书'},
      ],
      open: (book) async { opened = book['bookUrl']; },
      save: (key, value) async => db.preferences(settings..[key] = value),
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
    expect(find.text('本地书籍'), findsOneWidget);
    expect(find.text('全部'), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow), findsNothing);
    await tester.tap(find.text('雪国'));
    await tester.pump();
    await wait('雪国');
    expect(opened, url);
    Future<void> toggle(String name) async {
      await tap(find.byTooltip('更多'));
      await tap(find.ancestor(of: find.text(name), matching: find.byType(CheckedPopupMenuItem<String>)));
    }
    await toggle('TXT 导出图片');
    expect(db.exportPictureFile, isTrue);
    await toggle('TXT 导出图片');
    expect(db.exportPictureFile, isFalse);
    final directory = (await tester.runAsync(() => root.createTemp('exported-')))!;
    await tap(find.text('导出'));
    await tap(find.text('手动输入'));
    await tester.enterText(find.byType(TextField), directory.path);
    await tap(find.text('确定'));
    await wait('已生成 TXT');
    expect(settings['exportBookPath'], directory.uri.toString());
    final file = (await tester.runAsync(() => directory.list().single))!;
    expect(file.path, endsWith('.txt'));
    expect(await tester.runAsync(() => File(file.path).readAsString()), contains('雪。'));
    await tap(find.byTooltip('更多'));
    await tester.ensureVisible(find.text('导出格式(txt)'));
    await tap(find.text('导出格式(txt)'));
    await tap(find.text('epub'));
    expect(db.exportType, 'EPUB');
    await tap(find.byTooltip('更多'));
    await tester.ensureVisible(find.text('导出编码(UTF-8)'));
    await tap(find.text('导出编码(UTF-8)'));
    await tap(find.text('GB18030'));
    expect(db.exportCharset, 'GB18030');
    await toggle('自定义Epub导出章节');
    await tap(find.text('导出'));
    await wait('选择待导出章节');
    await tester.pumpAndSettle();
    await tap(find.text('确定'));
    await wait('请输入正确的范围');
    await tap(find.text('取消'));
    await tap(find.byTooltip('批量下载或导出'));
    expect(find.text('下载全部'), findsNothing);
    expect(find.text('上传全部 EPUB 到 WebDAV'), findsOneWidget);
    await tap(find.text('导出全部 EPUB'));
    expect(find.text('导出 EPUB · 1 本'), findsOneWidget);
    await tap(find.text('取消'));
    await tap(find.byTooltip('分组'));
    await tester.tap(find.ancestor(of: find.text('有声书'), matching: find.byType(CheckedPopupMenuItem<int>)));
    await tester.pump(const Duration(milliseconds: 500));
    await wait('此分组没有可缓存的书籍');
  });

  testWidgets('网络书显示规范作者和缓存计数，分卷仅访问选中章节', (tester) async {
    final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('online-cache-')))!;
    addTearDown(() => root.delete(recursive: true));
    final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
    addTearDown(db.close);
    final destination = (await tester.runAsync(() => root.createTemp('out-')))!;
    final settings = <String, Object>{
      'exportBookPath': destination.uri.toString(), 'enableCustomExport': true, 'exportType': 1,
      'episodeExportFileName': 'name + "_" + epubIndex',
    };
    db.preferences(settings);
    await tester.runAsync(() async {
      const source = {'bookSourceUrl': 'https://test.invalid', 'bookSourceName': '测试'};
      await db.importSources(false, false, [source]);
      final saved = await db.source(false, 'https://test.invalid');
      await db.onlineBook({
        'origin': 'https://test.invalid', 'bookUrl': 'book', 'tocUrl': 'directory',
        'name': '月夜', 'author': '作者：林 著',
      }, [
        for (var i = 1; i <= 3; i++)
          {'title': '第$i章', 'url': 'page$i', 'volume': false, 'vip': false, 'pay': false},
      ], saved['lastUpdateTime']);
      final chapters = await db.directory('book');
      for (final i in [0, 2]) {
        await db.cacheText(saved, chapters[i], ChapterContent('内容$i'));
      }
    });
    await tester.pumpWidget(MaterialApp(home: CacheScreen(
      db: db, group: -1, sort: 0, groups: const [{'groupId': -1, 'groupName': '全部'}],
      open: (_) async => fail('unexpected details page'),
      save: (key, value) async => db.preferences(settings..[key] = value),
      refresh: (_) async => fail('existing directory'),
    )));
    Future<void> wait(String text) async {
      for (var i = 0; i < 200 && find.text(text).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      expect(find.text(text), findsOneWidget);
    }
    await wait('已下载 2/3');
    expect(find.text('作者：林'), findsOneWidget);
    expect(find.byTooltip('开始'), findsOneWidget);
    await tester.tap(find.text('导出'));
    await wait('选择待导出章节');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '1,3');
    await tester.tap(find.text('确定'));
    await wait('已生成 EPUB');
    expect(await tester.runAsync(() => destination.list().map((f) => f.uri.pathSegments.last).toList()),
        unorderedEquals(['月夜_1.epub', '月夜_2.epub']));
    expect(await tester.runAsync(() => db.cachedPages('book')), {0, 2});
  });
}
