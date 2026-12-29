import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/book_info.dart';

void main() {
  test('详情与搜索按原版顺序显示字数、分类，空标签不占位置', () {
    expect(bookKinds({'wordCount': '12万字', 'kind': '小说,,校园\n青春'}), ['12万字', '小说', '校园', '青春']);
    expect(bookKinds({}), isEmpty);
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
      expect(find.text('查看目录'), findsNothing);
      await tester.tap(find.text('放入书架'));
      await tester.pumpWidget(page(true));
      await tester.pumpAndSettle();
      expect(find.byType(ImageFiltered), landscape ? findsNothing : findsOneWidget);
      final card = find.descendant(of: find.byType(Card), matching: find.byKey(cover));
      expect(tester.getSize(card), landscape ? const Size(130, 182) : const Size(110, 154));
      await tester.longPress(card);
      expect(find.text('3KB'), findsOneWidget);
      expect(find.text('目录：第一章'), findsOneWidget);
      for (final text in ['雪国', '作者：作者 林', '来源：来源', '换源', '设置分组', '查看目录', '删除书籍', '阅读']) {
        await tester.ensureVisible(find.text(text));
        await tester.pumpAndSettle();
        await tester.tap(find.text(text));
      }
      await tester.tap(find.byTooltip('分享'));
      await tester.tap(find.byTooltip('编辑'));
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('关闭更新'));
      await tester.pumpAndSettle();
      expect(calls, ['shelf', 'photo', 'name', 'author', 'origin', 'source', 'group', 'toc',
        'shelf', 'read', '分享', '编辑书籍', '关闭更新']);
    });
  }
}
