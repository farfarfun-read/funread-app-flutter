import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart' show Library;
import 'package:funread_app_flutter/library_contents.dart' show chooseChapter;
import 'package:funread_app_flutter/toc.dart';
import 'package:funread_app_flutter/toc_search.dart';

class _Library extends Fake implements Library {
  final reversals = <(int, String, bool)>[];
  @override
  bool tocUiUseReplace = false;

  @override
  Future<void> displayTitles(Map book, List<Map> entries, {int? converter}) async {
    for (final row in entries) {
      if (row['title'] == '书') row.addAll({'rawTitle': '书', 'convertedTitle': '書', 'title': '书页'});
    }
  }

  @override
  Future<int> reverseToc(Map book, int index, String key, bool reversed) async {
    reversals.add((index, key, reversed));
    return 3;
  }

  @override
  Future<List<Map>> marks(Map book) async => [];

  @override
  Future<Set<int>> cachedPages(String url) async => {1};

  @override
  Future<List> mediaList(String url) async => [];

  @override
  Future<List<Map>> directory(String url, [String query = '']) async => [
    {'index': 1, 'url': 'changed', 'wordCount': '90字'},
    {'index': 2, 'url': 'c1', 'wordCount': '17字'},
  ];
}

void main() {
  testWidgets('目录导航使用原版工具栏宽度，搜索框先清空内容再关闭', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(useMaterial3: false, appBarTheme: const AppBarThemeData(foregroundColor: Colors.white)),
      home: TocScreen(
        entries: const [{'title': '前言', 'index': 0}, {'title': '第一章', 'index': 1}],
        index: 0, load: () async => [], write: (_, _) async {}, export: (_, _) async {},
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.byIcon(Icons.search)).dx, 256);
    expect(tester.getCenter(find.byIcon(Icons.more_vert)).dx, 298);
    expect(tester.getCenter(find.text('目录')).dx, 118);
    expect(tester.getCenter(find.text('书签')).dx, 170);
    expect(tester.widget<Icon>(find.byIcon(Icons.check)).color, const Color(0xa6000000));
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '前言');
    await tester.pumpAndSettle();
    expect(find.text('第一章'), findsNothing);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('第一章'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.byType(TabBar), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  test('目录和书签筛选与 SQLite LIKE 一样接受通配符，单字符支持表情', () {
    expect(tocSearch('P_RT%2')('Part 42'), isTrue);
    expect(tocSearch('第_章')('第😀章'), isTrue);
    expect(tocSearch('第_章')('第十二章'), isFalse);
    expect(tocSearch('É')('é'), isFalse);
    expect(tocSearch('%[.*]')('第一章 [.*]'), isTrue);
    expect(tocSearch('%%%')(''), isTrue);
    expect(tocSearch('a%a')('a'), isFalse);
  });

  for (final type in [32, 64]) {
    testWidgets('媒体目录按网址识别已解析章节，反转后仍对应同一章，预填时长不算缓存 type=$type', (tester) async {
      final db = _Library();
      final resolved = {'c0'};
      await tester.pumpWidget(MaterialApp(home: Builder(
        builder: (context) => TextButton(onPressed: () => chooseChapter(context, db, {
          'origin': 'source', 'bookUrl': 'test', 'lastCheckTime': 1, 'type': type, 'totalChapterNum': 3,
        }, [
          for (var i = 0; i < 3; i++) {'title': '第${i + 1}章', 'index': i, 'url': 'c$i', 'end': 120000},
        ], 1, resolvedMedia: resolved), child: const Text('目录入口')),
      )));
      await tester.tap(find.text('目录入口'));
      await tester.pumpAndSettle();
      final cloud = find.byWidgetPredicate((w) => w is ImageIcon && w.semanticLabel == '未缓存');
      void verify() {
        expect(cloud, findsOneWidget);
        expect(tester.getCenter(cloud).dy, tester.getCenter(find.text('第3章')).dy);
        expect(tester.getCenter(find.byIcon(Icons.check)).dy, tester.getCenter(find.text('第2章')).dy);
      }
      verify();
      await tester.tap(find.byTooltip('更多选项'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('反转目录'));
      await tester.pumpAndSettle();
      verify();
      expect(resolved, {'c0'});
    });
  }

  testWidgets('临时目录跟随简繁和净化设置，保留书源队列原始标题', (tester) async {
    final db = _Library();
    const rows = [{'title': '书', 'url': 'c0', 'index': 0}];
    await tester.pumpWidget(MaterialApp(home: Builder(
      builder: (context) => TextButton(onPressed: () => chooseChapter(context, db, const {
        'origin': 'source', 'bookUrl': 'book', 'type': 8,
      }, rows, 0, persistOrder: false), child: const Text('目录入口')),
    )));
    for (final replace in [false, true]) {
      db.tocUiUseReplace = replace;
      await tester.tap(find.text('目录入口'));
      await tester.pumpAndSettle();
      expect(find.text(replace ? '书页' : '書'), findsOneWidget);
      expect(find.text('书(1/1)'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('已打开的在线目录按网址显示预读后的字数，混合行高与分卷分别计算', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Builder(
      builder: (context) => TextButton(onPressed: () => chooseChapter(context, _Library(), const {
        'origin': 'source', 'bookUrl': 'book', 'type': 8,
      }, [
        for (var i = 0; i < 3; i++) {'title': '条目$i', 'index': i, 'url': 'c$i', 'isVolume': i == 0 ? 1 : 0},
      ], 0, onReordered: (_) async {}), child: const Text('目录入口')),
    )));
    await tester.tap(find.text('目录入口'));
    await tester.pumpAndSettle();
    expect(find.text('90字'), findsNothing);
    expect(find.text('17字'), findsOneWidget);
    double height(String title) => tester.getSize(find.ancestor(of: find.text(title), matching: find.byType(InkWell)).first).height;
    expect(height('条目0'), height('条目2'));
    expect(height('条目0'), lessThan(height('条目1')));
    await tester.longPress(find.text('条目1'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(SnackBar), matching: find.text('条目1')), findsOneWidget);
  });

  testWidgets('反转保留当前序号和底栏，返回从原序号的章首读，点选则使用反转后的序号', (tester) async {
    final db = _Library();
    (int, int)? result;
    await tester.pumpWidget(MaterialApp(home: Builder(
      builder: (context) => TextButton(onPressed: () async {
        result = await chooseChapter(context, db, const {
          'origin': 'loc_book', 'bookUrl': 'test.txt', 'lastCheckTime': 1, 'type': 8, 'totalChapterNum': 3,
        }, [
          for (var i = 0; i < 3; i++) {'title': '第${i + 1}章', 'index': i, 'url': 'c$i'},
        ], 0);
      }, child: const Text('目录入口')),
    )));
    for (final back in [true, false]) {
      await tester.tap(find.text('目录入口'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('更多选项'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('反转目录'));
      await tester.pumpAndSettle();
      expect(db.reversals.last, (0, 'c0', true));
      expect(find.text('第1章(1/3)'), findsOneWidget);
      expect(tester.getCenter(find.byIcon(Icons.check)).dy, tester.getCenter(find.text('第3章')).dy);
      await tester.tap(back ? find.byType(BackButton) : find.text('第1章'));
      await tester.pumpAndSettle();
      expect(result, (back ? 0 : 2, 0));
    }
  });

  testWidgets('the table of contents scopes searches, sorting and exports to the active tab', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    bool? markdown, words, replace, split;
    await tester.pumpWidget(
      MaterialApp(
        home: TocScreen(
          colors: const {'accent': 0xff2468ac, 'background': 0xfff5f6fa, 'bottom': 0xffebedf7},
          onSplit: (value) => split = value,
          onReplace: (value) => replace = value,
          onWords: (value) => words = value,
          entries: [
            for (var i = 1; i <= 3; i++) {
              'title': '净化 $i', 'rawTitle': 'Part $i', if (i == 2) 'convertedTitle': '轉換 2',
              'index': i - 1, 'wordCount': '100字', 'isVolume': i == 1 ? 1 : 0,
              'tag': '更新于昨天', 'isVip': 1, 'isPay': i == 3 ? 0 : 1,
            },
          ],
          index: 1,
          cached: const {1},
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
            markdown = value.md;
            expect(rows.single['time'], 1234);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('100字'), findsNWidgets(2));
    expect(find.text('更新于昨天'), findsNWidgets(2));
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    expect(tester.widget<TabBar>(find.byType(TabBar)).indicatorColor, const Color(0xff2468ac));
    expect(tester.widget<Text>(find.text('轉換 2')).style!.color, const Color(0xff2468ac));
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(find.byWidgetPredicate((widget) => widget is ImageIcon && widget.semanticLabel == '未缓存'), findsOneWidget);
    expect(find.byTooltip('顶部'), findsOneWidget);
    expect(find.byTooltip('底部'), findsOneWidget);
    await tester.tap(find.byTooltip('更多选项'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.byIcon(Icons.check_box_outline_blank)).dx,
        greaterThan(tester.getCenter(find.text('使用替换')).dx));
    await tester.tap(find.text('拆分超长章节'));
    await tester.pumpAndSettle();
    expect(split, isFalse);
    await tester.tap(find.byTooltip('更多选项'));
    await tester.pumpAndSettle();
    for (final active in [true, false]) {
      await tester.tap(find.text('使用替换'));
      await tester.pumpAndSettle();
      expect(replace, active);
      expect(find.text(active ? '净化 2' : '轉換 2'), findsOneWidget);
      expect(find.text('Part 2(2/3)'), findsOneWidget);
      await tester.tap(find.byTooltip('更多选项'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('加载字数'));
    await tester.pumpAndSettle();
    expect(words, isFalse);
    expect(find.text('100字'), findsNothing);
    expect(find.text('更新于昨天'), findsNWidgets(2));
    expect(find.text('Part 2(2/3)'), findsOneWidget);
    await tester.tap(find.byTooltip('更多选项'));
    await tester.pumpAndSettle();
    expect(find.text('导出(MD)'), findsNothing);
    await tester.tap(find.text('反转目录'));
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
      if (!marks) expect(find.text('Part 2(2/3)'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text(marks ? 'Test note' : 'Part 1'), findsOneWidget);
    }
    await tester.tap(find.byTooltip('更多选项'));
    await tester.pumpAndSettle();
    expect(find.text('反转目录'), findsNothing);
    await tester.tap(find.text('导出(MD)'));
    await tester.pumpAndSettle();
    expect(markdown, isTrue);
  });
}
