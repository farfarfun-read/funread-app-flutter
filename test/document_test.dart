import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/document.dart';

void main() {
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
