import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/document.dart';

void main() {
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
