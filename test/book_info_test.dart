import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/book_info.dart';
import 'package:funread_app_flutter/api.dart' show Library;
import 'package:funread_app_flutter/library_book_info.dart';

class _Books extends Fake implements Library {
  @override
  Future<List<Map>> candidates(String name) async => [];
  @override
  Future<List<Map>> allSources(bool rss) async => [];
  @override
  Future<void> saveBookCover(Map book, String cover, {bool automatic = false}) async {
    writes.add((cover, automatic));
    row = {...book, 'customCoverUrl': cover};
  }
  final writes = <(String, bool)>[];
  @override
  Future<Map> source(bool rss, String key) async => {
    'bookSourceUrl': key, 'loginUrl': 'https://book.test/login', 'variableComment': '自定义说明',
  };
  @override
  Future<void> saveBookVariable(Map book, String value) async {
    row = {...book, 'variable': '{"custom":"$value"}'};
  }
  Map? row = <String, dynamic>{
    'bookUrl': 'url', 'name': '山中来信', 'origin': 'site', 'originName': '内网书库',
    'author': '林舟', 'group': 0, 'type': 8, 'canUpdate': 1, 'durChapterTitle': '序言',
  };
  @override
  Future<Map?> book(String url) async => row;
  @override
  Future<List<Map>> groups({bool all = false}) async => [
    {'groupId': 1, 'groupName': '收藏'}, {'groupId': 2, 'groupName': '散文'}, {'groupId': 4, 'groupName': '历史'},
  ];
}

void main() {
  const colors = {
    'primary': 0xff000000, 'background': 0xffffffff, 'bottom': 0xffffffff,
    'text': 0xff333333, 'secondary': 0xff666666, 'summary': 0xff666666, 'accent': 0xff006622,
  };
  testWidgets('补封面不阻塞详情，已有图片、用户选择和关闭页面均优先于后台查询', (tester) async {
    final books = _Books();
    final initial = books.row!;
    final calls = <String>[];
    Future<Completer<String>> open({String? image}) async {
      final pending = Completer<String>();
      books.row = {...initial, 'coverUrl': image};
      await tester.pumpWidget(MaterialApp(home: LibraryBookInfo(
        key: UniqueKey(), library: books, saved: books.row, matches: const [], colors: colors,
        loadCover: (_) => null, findCover: (name) { calls.add(name); return pending.future; },
        cover: (row, {background = false}) => ExcludeSemantics(child: Text(row['customCoverUrl'] ?? '默认图')),
        search: (_) async {}, editOrigin: (_) async {}, read: (_, {chapter, position, keepPreview, changed}) async {},
        pickGroups: (_) async => null, pickSource: (_) async => null, savedAction: (_, _) async => null,
      )));
      await tester.pumpAndSettle();
      expect(find.text('阅读'), findsOneWidget);
      return pending;
    }
    await open(image: '原图');
    expect(calls, isEmpty);
    final complete = await open();
    expect(calls, ['山中来信']);
    expect(find.text('默认图'), findsWidgets);
    complete.complete('规则图');
    await tester.pumpAndSettle();
    expect(find.text('规则图'), findsWidgets);
    expect(books.writes, [('规则图', true)]);
    final delayed = await open();
    await tester.tap(find.bySemanticsLabel('封面').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('默认封面'));
    await tester.pumpAndSettle();
    delayed.complete('迟到的图');
    await tester.pumpAndSettle();
    expect(books.row!['customCoverUrl'], 'use_default_cover');
    final closed = await open();
    await tester.pumpWidget(const SizedBox());
    closed.complete('已关闭');
    await tester.pumpAndSettle();
    expect(books.writes, [('规则图', true), ('use_default_cover', false)]);
  });

  testWidgets('已入架书籍修改分组和阅读后保留详情，删除后退出', (tester) async {
    final books = _Books();
    String? lastAction;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Scaffold(
      body: TextButton(onPressed: () => Navigator.push<void>(context, MaterialPageRoute(
        builder: (_) => LibraryBookInfo(
          library: books, saved: books.row, matches: const [],
          loadCover: (_) => null,
          colors: colors,
          cover: (_, {background = false}) => const SizedBox.expand(), search: (_) async {}, editOrigin: (_) async {},
          read: (_, {chapter, position, keepPreview, changed}) async {},
          pickGroups: (_) async => null, pickSource: (_) async => null,
          savedAction: (book, action) async {
            lastAction = action;
            if (action == 'group') books.row = {...book, 'group': 5};
            if (action == 'read') books.row = {...book, 'durChapterTitle': '第二章'};
            if (action == 'shelf') books.row = null;
            return null;
          },
        ),
      )), child: const Text('打开')),
    ))));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('封面').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('默认封面'));
    await tester.pumpAndSettle();
    expect(books.row!['customCoverUrl'], 'use_default_cover');
    expect(books.row!['durChapterTitle'], '序言');
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.text('登录'), findsOneWidget);
    expect(find.text('设置源变量'), findsOneWidget);
    expect(find.text('拆分超长章节'), findsNothing);
    expect(find.text('离线、搜索与导出'), findsNothing);
    await tester.tap(find.text('设置书籍变量'));
    await tester.pumpAndSettle();
    expect(find.text('自定义说明\n书籍变量可在js中通过book.getVariable("custom")获取'), findsOneWidget);
    expect(find.text('请勿填写密码或 Cookie。'), findsNothing);
    await tester.enterText(find.byType(TextFormField), '章节');
    await tester.pumpAndSettle();
    expect(find.text('请勿填写密码或 Cookie。'), findsOneWidget);
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();
    expect(books.row!['variable'], '{"custom":"章节"}');
    await tester.longPress(find.text('阅读'));
    await tester.pumpAndSettle();
    expect(lastAction, '离线、搜索与导出');
    for (final label in ['设置分组', '阅读']) {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(find.text('分组：收藏,历史'), findsOneWidget);
    expect(find.text('目录：第二章'), findsOneWidget);
    await tester.tap(find.text('删除书籍'));
    await tester.pumpAndSettle();
    expect(find.text('打开'), findsOneWidget);
  });

  testWidgets('试读退出在正文上提示，取消后重问，确定后留在阅读页，否直接退出', (tester) async {
    var saves = 0;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Scaffold(
      body: TextButton(onPressed: () {
        final route = MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('正文')));
        Navigator.push<void>(context, route);
        attachPreviewPrompt(route, '山中来信', () async { saves++; }, colors);
      }, child: const Text('试读')),
    ))));
    Future<void> back() async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    for (final choice in ['否', '确定']) {
      await tester.tap(find.text('试读'));
      await tester.pumpAndSettle();
      await back();
      expect(find.text('是否将《山中来信》放入书架？'), findsOneWidget);
      await back();
      expect(find.text('正文'), findsOneWidget);
      await back();
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
      if (choice == '确定') {
        expect(saves, 1);
        expect(find.text('正文'), findsOneWidget);
        await back();
      } else {
        expect(saves, 0);
      }
      expect(find.text('试读'), findsOneWidget);
    }
  });

  testWidgets('入架写入期间拦住返回和重复提交，失败后允许重试', (tester) async {
    final pending = Completer<void>();
    var attempts = 0;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Scaffold(
      body: TextButton(onPressed: () {
        final route = MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('正文')));
        Navigator.push<void>(context, route);
        attachPreviewPrompt(route, '山中来信', () async {
          if (++attempts == 1) await pending.future;
        }, colors);
      }, child: const Text('试读')),
    ))));
    await tester.tap(find.text('试读'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pump();
    await tester.tap(find.text('确定'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(attempts, 1);
    expect(find.text('放入书架'), findsOneWidget);
    pending.completeError(const FormatException('书籍已变更'));
    await tester.pumpAndSettle();
    expect(find.textContaining('入架失败'), findsOneWidget);
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('放入书架'), findsNothing);
    expect(find.text('正文'), findsOneWidget);
  });

  testWidgets('移除书籍默认保留文件，明确勾选后才删除应用内副本', (tester) async {
    bool? removeFile;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Scaffold(
      body: TextButton(onPressed: () async {
        removeFile = await confirmRemoveBook(context, colors, privateCopy: true);
      }, child: const Text('移除')),
    ))));
    for (final result in [null, false, true]) {
      await tester.tap(find.text('移除'));
      await tester.pumpAndSettle();
      expect(find.text('是否确认删除？'), findsOneWidget);
      if (result == true) await tester.tap(find.text('删除源文件'));
      await tester.tap(find.text(result == null ? '否' : '是'));
      await tester.pumpAndSettle();
      expect(removeFile, result);
    }
  });

  test('详情与搜索按原版顺序显示字数、分类，空标签不占位置', () {
    expect(bookKinds({'wordCount': '12万字', 'kind': '小说,,校园\n青春'}), ['12万字', '小说', '校园', '青春']);
    expect(bookKinds({}), isEmpty);
  });
  testWidgets('详情弧线随屏幕密度平滑过渡，图标裁去透明外沿，强调按钮保留字号与文字对比度', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const screen = Key('screen'), cover = Key('cover');
    for (final ratio in [1.0, 2.0]) {
      tester.view.devicePixelRatio = ratio;
      tester.view.physicalSize = const Size(320, 640) * ratio;
      await tester.pumpWidget(MaterialApp(home: RepaintBoundary(key: screen, child: BookInfoScreen(
        book: const {
          'name': '山海', 'by': '林', 'author': '林', 'from': '来源', 'latest': '终章', 'group': '',
          'kinds': [], 'toc': '前言', 'intro': '', 'shelf': true,
        },
        ink: true, colors: colors, cover: (_) => const SizedBox.expand(key: cover),
        actions: const [], onAction: (_) {},
      ))));
      await tester.pumpAndSettle();
      final top = tester.getTopLeft(find.byKey(cover)).dy + 90 - 3;
      final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(screen));
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: ratio);
        try {
          final bytes = (await image.toByteData())!;
          for (final x in [1, 11, 27, 54, 75]) {
            final column = (x * ratio).round();
            final t = (column + .5) / image.width;
            final y = (top + 36 - 72 * t * (1 - t)) * ratio;
            int value(int row) => bytes.getUint8(4 * (image.width * row + column));
            expect(value(y.floor() - 1), 0);
            expect(value(y.floor()), closeTo(255 * (1 - y % 1), 4));
            expect(value(y.floor() + 1), 255);
          }
        } finally {
          image.dispose();
        }
      });
      for (final asset in ['author', 'web_outline', 'book_last', 'groups', 'folder_open']) {
        final icon = find.image(AssetImage('assets/navigation/$asset.png'));
        final bounds = find.ancestor(of: icon, matching: find.byType(ClipRect)).first;
        expect(tester.getSize(icon), const Size(16, 16));
        expect(tester.getSize(bounds), const Size(16, 14));
        expect(tester.getCenter(icon), tester.getCenter(bounds));
      }
      for (final label in ['换源', '设置分组', '查看目录']) {
        final button = tester.widget<Text>(find.text(label));
        expect(button.style!.fontSize, 12);
        expect(button.style!.color, Colors.white);
        final ink = tester.widget<InkWell>(find.widgetWithText(InkWell, label));
        expect(ink.highlightColor, const Color(0x1a000000));
        expect(ink.splashFactory, NoSplash.splashFactory);
      }
      if (ratio == 1) {
        final style = tester.widget<Text>(find.text('换源')).style!.copyWith(fontFamily: 'ButtonDigits');
        await tester.runAsync(() async {
          // Use the bundled Roboto digits for antialiased edges instead of the test font's solid boxes.
          await (FontLoader('ButtonDigits')..addFont(rootBundle.load('android/app/src/main/assets/font/number.ttf'))).load();
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder);
          for (final (i, sample) in [style.copyWith(shadows: const []), style].indexed) {
            final painter = TextPainter(text: TextSpan(text: '2468', style: sample), textDirection: TextDirection.ltr)
              ..layout();
            painter.paint(canvas, Offset(2, 24.0 * i));
            painter.dispose();
          }
          final picture = recorder.endRecording();
          final image = await picture.toImage(48, 48);
          picture.dispose();
          try {
            final bytes = (await image.toByteData())!;
            var edges = 0;
            for (var i = 3; i < 48 * 24 * 4; i += 4) {
              final before = bytes.getUint8(i);
              final after = bytes.getUint8(i + 48 * 24 * 4);
              if (before > 0 && before < 255) edges++;
              expect(after, closeTo(before + .91 * before * (255 - before) / 255, 2));
            }
            expect(edges, greaterThan(16));
          } finally {
            image.dispose();
          }
        });
      }
    }
  });
  testWidgets('本地书来源名不可编辑，换源按钮仍然可用', (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(MaterialApp(home: BookInfoScreen(
      book: const {
        'name': '山中来信', 'by': '林舟', 'author': '林舟', 'from': '来信.txt',
        'latest': '终章', 'group': '', 'kinds': ['248字', '710 b'],
        'toc': '序言', 'intro': '', 'shelf': true, 'local': true,
      },
      colors: colors, cover: (_) => const SizedBox.expand(), actions: const [], onAction: calls.add,
    )));
    await tester.tap(find.text('来源：来信.txt'));
    expect(calls, isEmpty);
    await tester.tap(find.text('换源'));
    expect(calls, ['source']);
    expect(tester.getTopLeft(find.text('248字')).dx, lessThan(tester.getTopLeft(find.text('710 b')).dx));
  });
  for (final landscape in [false, true]) {
    testWidgets('book info, shelf and chapter actions in landscape=$landscape', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = landscape ? const Size(900, 500) : const Size(420, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final calls = <String>[];
      const cover = Key('cover');
      Widget page(bool shelf) => MaterialApp(home: BookInfoScreen(
        book: {
          'name': '雪国', 'by': '作者 林', 'author': '林', 'from': '来源',
          'latest': '终章', 'group': '经典', 'kinds': ['小说', '3KB'],
          'toc': '第一章', 'intro': '简介', 'shelf': shelf, 'hasToc': shelf,
        },
        ink: landscape,
        colors: const {
          'primary': 0xff000000, 'background': 0xffffffff, 'bottom': 0xffffffff,
          'text': 0xff333333, 'secondary': 0xff666666, 'summary': 0xff666666, 'accent': 0xff006622,
        },
        cover: (_) => const SizedBox.expand(key: cover),
        actions: const ['关闭更新'],
        onAction: calls.add,
      ));
      await tester.pumpWidget(page(false));
      expect(find.byTooltip('编辑'), findsNothing);
      expect(tester.getCenter(find.byTooltip('分享')).dx, tester.view.physicalSize.width - 64);
      expect(tester.widget<Text>(find.text('雪国')).style!.letterSpacing, 0);
      expect(tester.widget<Text>(find.text('雪国')).style!.fontSize, landscape ? 18 : 20);
      expect(tester.widget<Text>(find.text('雪国')).maxLines, landscape ? 1 : 2);
      expect(tester.widget<Text>(find.text('换源')).style!.fontSize, landscape ? 13 : 12);
      final shelf = tester.getRect(find.ancestor(of: find.text('放入书架'), matching: find.byType(InkWell)).first);
      final read = tester.getRect(find.ancestor(of: find.text('阅读'), matching: find.byType(InkWell)).first);
      expect(shelf.height, landscape ? 50 : 46);
      expect(read.left - shelf.right, landscape ? 0 : 10);
      expect(read.right, tester.view.physicalSize.width - (landscape ? 0 : 16));
      if (landscape) {
        expect(shelf.left, 450);
        expect(tester.getTopLeft(find.text('来源：来源')).dx, 484);
        final author = tester.getRect(find.text('作者：林'));
        expect(author.center.dx - 9, 222);
        expect(author.center.dy, greaterThan(tester.getBottomLeft(find.text('3KB')).dy));
      }
      expect(find.text('查看目录'), findsNothing);
      await tester.tap(find.text('放入书架'));
      await tester.pumpWidget(page(true));
      await tester.pumpAndSettle();
      expect(find.byType(ImageFiltered), landscape ? findsNothing : findsOneWidget);
      final card = find.descendant(of: find.byType(Card), matching: find.byKey(cover));
      expect(tester.getSize(card), landscape ? const Size(130, 182) : const Size(110, 154));
      expect(tester.widget<Card>(find.byType(Card)).shadowColor, Colors.black45);
      final coverButton = find.ancestor(of: card, matching: find.byType(InkWell)).first;
      await tester.tap(coverButton);
      await tester.longPress(coverButton);
      expect(find.text('3KB'), findsOneWidget);
      expect(find.text('目录：第一章'), findsOneWidget);
      expect(tester.widget<Text>(find.text('作者：林')).style!.color, const Color(0xff666666));
      for (final text in ['雪国', '作者：林', '来源：来源', '换源', '设置分组', '查看目录', '删除书籍', '阅读']) {
        expect(find.text(text), findsOneWidget);
        await tester.ensureVisible(find.text(text));
        await tester.pumpAndSettle();
        await tester.tap(find.text(text));
      }
      await tester.tap(find.byTooltip('分享'));
      await tester.tap(find.byTooltip('编辑'));
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(PopupMenuItem<String>)).width, 196);
      await tester.tap(find.text('关闭更新'));
      await tester.pumpAndSettle();
      expect(calls, ['shelf', 'cover', 'photo', 'name', 'author', 'origin', 'source', 'group', 'toc',
        'shelf', 'read', '分享', '编辑书籍', '关闭更新']);
    });
  }
}
