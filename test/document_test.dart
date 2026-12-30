import 'dart:math' show max;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/document.dart';

void main() {
  testWidgets('规则帮助首行二级标题留出字顶间距，英文字段名和中文列表按各自行高显示', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ReaderDocument(
      content: '## 字典规则说明\n\n* urlRule\n    * 同书源的url规则\n* showRule\n    * 显示内容',
      markdown: true, color: Colors.black, link: (_) async {},
    ))));
    await tester.pumpAndSettle();
    Rect rect(String label) => tester.getRect(find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText() == label));
    expect(rect('字典规则说明').top, tester.getTopLeft(find.byType(SingleChildScrollView)).dy + 2);
    expect(rect('urlRule').top - rect('字典规则说明').bottom, 17);
    expect(rect('同书源的url规则').top - rect('urlRule').top, 16);
    expect(rect('showRule').top - rect('同书源的url规则').top, 20);
    expect(rect('显示内容').top - rect('showRule').top, 16);
    expect(rect('显示内容').left - rect('showRule').left, 24);
  });

  testWidgets('帮助各级标题和正文保持原版行高、分隔线与段间距，支持放大字体', (tester) async {
    Finder rich(String text) => find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText() == text);
    Rect rect(String text) => tester.getRect(rich(text));
    for (final scale in [1.0, 1.4]) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: ReaderDocument(
          content: '# 阅读帮助\n\n> 提示\n\n## 主菜单\n\n正文\n\n### 新手问题\n\n解答',
          markdown: true, color: Colors.black, link: (_) async {},
        ),
      ))));
      await tester.pumpAndSettle();
      for (final (title, size, line) in [('阅读帮助', 28, 1.41), ('主菜单', 21, 1.28), ('新手问题', 16, 1.5)]) {
        final heading = tester.widget<RichText>(rich(title));
        expect(heading.text.style?.height, closeTo(line, .001));
        expect(heading.text.style?.fontSize, closeTo(size * scale, .001));
      }
      // The 1 dp rule sits above the gap. Adjacent paragraph margins
      // collapse with heading margins and can grow beyond them at 1.4x.
      final paragraph = 14 * scale;
      expect(rect('提示').top - rect('阅读帮助').bottom, 17);
      expect(rect('主菜单').top - rect('提示').bottom, closeTo(max(18, paragraph), .001));
      expect(rect('正文').top - rect('主菜单').bottom, closeTo(1 + max(16, paragraph), .001));
      expect(rect('解答').top - rect('新手问题').bottom, closeTo(max(16, paragraph), .001));
    }
  });

  testWidgets('帮助列表圆点在缩进中居中，保留嵌套空心圆、编号与发布说明的独立格式', (tester) async {
    const text = '* 第一层\n    * 第二层\n\n1. 有序标题';
    Future<void> show({bool notes = false}) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: ReaderDocument(
        key: ValueKey(notes), content: text, markdown: true, notes: notes,
        color: const Color(0xa6000000), link: (_) async {},
      ))));
      await tester.pumpAndSettle();
    }
    final circles = find.byWidgetPredicate((w) =>
        w is DecoratedBox && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).shape == BoxShape.circle);
    Finder rich(String text) => find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText() == text);
    await show();
    expect(circles, findsNWidgets(2));
    for (final (i, title) in ['第一层', '第二层'].indexed) {
      // Nested markers are built before their parent's marker.
      final circle = find.byWidgetPredicate((w) =>
          w is DecoratedBox && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).shape == BoxShape.circle &&
          ((w.decoration as BoxDecoration).border != null) == (i == 1));
      expect(tester.getCenter(circle).dx, tester.getTopLeft(rich(title)).dx - 12);
      expect(tester.getSize(circle), Size.square(i == 0 ? 8 : 9));
    }
    expect(rich('1.'), findsOneWidget);
    await show(notes: true);
    expect(circles, findsNothing);
    expect(rich('1.'), findsOneWidget);
  });

  testWidgets('窄屏帮助引文只在左边缩进，温馨提示的“我的”保持在首行', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Center(child: SizedBox(width: 288, height: 444, child: ReaderDocument(
      content: '> 【温馨提示】本帮助可随时在「**我的**」页面右上角帮助按钮重新打开。\n\n### 新手问题',
      markdown: true, color: Colors.black, link: (_) async {},
    )))));
    await tester.pumpAndSettle();
    Finder rich(String part) => find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText().contains(part));
    final quote = rich('温馨提示'), heading = rich('新手问题');
    final body = tester.getRect(heading);
    final rect = tester.getRect(quote);
    expect(rect.left, body.left + 24);
    expect(rect.right, body.right);
    expect(rect.width, 240);
    expect(tester.widget<RichText>(heading).text.style?.fontSize, 16);
    final index = tester.widget<RichText>(quote).text.toPlainText().indexOf('我的');
    final paragraph = tester.renderObject<RenderParagraph>(quote);
    final boxes = paragraph.getBoxesForSelection(TextSelection(baseOffset: index, extentOffset: index + 2));
    expect(boxes.single.top, lessThan(20));
  });

  testWidgets('滚动帮助文档时保留上下左右的阅读边距', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ReaderDocument(
      content: '## 阅读界面主菜单\n\n${' * 顶部操作\n' * 60}',
      markdown: true, color: Colors.black, link: (_) async {},
    ))));
    await tester.pumpAndSettle();
    final viewport = find.byType(SingleChildScrollView);
    final bounds = tester.getRect(find.byType(ReaderDocument)).deflate(12);
    expect(tester.getRect(viewport), bounds);
    await tester.drag(viewport, const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels, greaterThan(0));
    expect(tester.getRect(viewport), bounds);
  });
}
