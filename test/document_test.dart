import 'dart:math' show max;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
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

  testWidgets('在线朗读帮助随应用提供原版的文本和语速变量说明', (tester) async {
    final help = await rootBundle.loadString('android/app/src/main/assets/web/help/md/httpTTSHelp.md');
    expect(help, contains('speakText //朗读文本'));
    expect(help, contains('speakSpeed //朗读速度'));
  });

  testWidgets('调试帮助示例保留缩进和换行，长链接按可见宽度折行', (tester) async {
    final help = await rootBundle.loadString('android/app/src/main/assets/web/help/md/debugHelp.md');
    const lines = '    line one\n  line two\n';
    await tester.pumpWidget(MaterialApp(home: Center(child: SizedBox(width: 288, child: ReaderDocument(
      content: '$help\n\n~~~\n$lines~~~', markdown: true, color: Colors.black, link: (_) async {},
    )))));
    await tester.pumpAndSettle();
    final viewport = tester.getRect(find.byType(SingleChildScrollView));
    Finder rich(String text) => find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText() == text);
    final url = rich('月票榜::https://www.qidian.com/rank/yuepiao?page={{page}}\n');
    final style = tester.widget<RichText>(url).text.style!;
    final box = tester.getRect(url);
    expect(style.fontSize, closeTo(14 * .87, .001));
    expect(style.fontFamily, 'monospace');
    expect(style.height! * style.fontSize!, closeTo(16, .001));
    expect(.6 * style.fontSize! + style.letterSpacing!, closeTo(7, .001));
    expect(box.left, viewport.left + 8);
    expect(box.right, viewport.right);
    expect(box.height, greaterThan(tester.getSize(rich('系统\n')).height));
    expect(rich(lines), findsOneWidget);
    expect(tester.widget<Scrollable>(find.byType(Scrollable)).axisDirection, AxisDirection.down);
  });

  testWidgets('帮助链接使用主题强调色，普通正文和跳转地址保持不变', (tester) async {
    final urls = <String>[];
    const accent = Color(0xff0567ab);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () => readerTextDialog(context, const {
        'primary': 0xff2435c8, 'accent': 0xff0567ab, 'background': 0xfff6f7fb,
      }, '帮助', '[帮助文档](https://example.org/docs)\n\n阅读正文', close: '关闭', link: (_, url) async => urls.add(url)),
      child: const Text('打开'),
    )))));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    Finder rich(String text) => find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText() == text);
    final link = rich('帮助文档');
    expect(tester.widget<RichText>(link).text.getSpanForPosition(const TextPosition(offset: 0))!.style!.color, accent);
    expect(tester.widget<RichText>(rich('阅读正文')).text.style!.color, const Color(0xa6000000));
    await tester.tapAt(tester.getTopLeft(link) + const Offset(6, 6));
    await tester.pumpAndSettle();
    expect(urls, ['https://example.org/docs']);
  });

  testWidgets('五列表格等宽并靠上排版，夜间底色隔行显示且链接可点', (tester) async {
    const table = '|甲|乙|丙|丁|戊|\n|---|---|---|---|---|\n'
        '|甲一|乙一|[链接](https://example.com/help)|丁一|多行文字内容|\n|甲二|乙二|丙二|丁二|戊二|';
    final links = <String>[];
    await tester.pumpWidget(MaterialApp(home: Center(child: SizedBox(width: 288, child: ReaderDocument(
      content: table, markdown: true, color: const Color(0xb3ffffff), link: (url) async => links.add(url),
    )))));
    await tester.pumpAndSettle();
    Finder rich(String text) => find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText() == text);
    Rect rect(String text) => tester.getRect(rich(text));
    final view = tester.getRect(find.byType(SingleChildScrollView));
    for (final (index, name) in ['甲', '乙', '丙', '丁', '戊'].indexed) {
      final bounds = rect(name);
      expect(bounds.left, closeTo(view.left + 4 + index * view.width / 5, .001));
      expect(bounds.width, closeTo(view.width / 5 - 8, .001));
      expect(tester.widget<RichText>(rich(name)).text.style?.fontWeight, FontWeight.w600);
    }
    expect(rect('甲一').top - rect('甲').bottom, 8);
    expect(rect('甲一').top, rect('多行文字内容').top);
    expect(rect('甲二').top - rect('多行文字内容').bottom, 8);
    final alternate = find.byWidgetPredicate((w) => w is DecoratedBox &&
        w.decoration is BoxDecoration && (w.decoration as BoxDecoration).color == const Color(0x16ffffff));
    expect(find.ancestor(of: rich('甲一'), matching: alternate), findsNothing);
    expect(find.ancestor(of: rich('甲二'), matching: alternate), findsOneWidget);
    await tester.tap(rich('链接'));
    await tester.pumpAndSettle();
    expect(links, ['https://example.com/help']);
  });

  testWidgets('放大帮助正文时嵌套列表依次使用实心圆、空心圆和方块并保持缩进', (tester) async {
    const ink = Color(0xa6023456);
    for (final scale in [1.0, 1.4, 2.0]) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: ReaderDocument(
          content: '* 一层\n    * 二层\n        * 三层', markdown: true, color: ink, link: (_) async {},
        ),
      ))));
      await tester.pumpAndSettle();
      final side = (scale * 8).floor().clamp(1, 12).toDouble();
      for (final (index, title) in ['一层', '二层', '三层'].indexed) {
        final label = find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText() == title);
        final marker = find.byWidgetPredicate((w) {
          if (w is! DecoratedBox || w.decoration is! BoxDecoration) return false;
          final d = w.decoration as BoxDecoration;
          return d.shape == (index == 2 ? BoxShape.rectangle : BoxShape.circle) &&
              (index == 1 ? d.border?.top.color == ink : d.color == ink);
        });
        expect(tester.getSize(marker), Size.square(side + (index == 1 ? 1 : 0)));
        expect(tester.getCenter(marker).dx, tester.getTopLeft(label).dx - 12);
      }
    }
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
