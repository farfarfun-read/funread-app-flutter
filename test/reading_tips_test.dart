import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/reading_tips.dart';

void main() {
  test('asymmetric insets reserve space only for visible bars and retain legacy spacing', () {
    const screen = Size(360, 640);
    expect(readerInsets({'padding': 12, 'vertical': 36}, screen, false),
        const EdgeInsets.symmetric(horizontal: 12, vertical: 36));
    const style = {'paddingLeft': 7, 'paddingRight': 19, 'paddingTop': 2, 'paddingBottom': 5,
      'headerPaddingTop': 3, 'footerPaddingBottom': 8};
    expect(readerInsets(style, screen, true), const EdgeInsets.fromLTRB(7, 2, 19, 43));
    expect(readerInsets(style, screen, true, density: 2).bottom, 42.5);
    expect(readerInsets(style, screen, true, scaler: const TextScaler.linear(2)).bottom, 60);
    expect(readerInsets({...style, 'showFooterLine': false}, screen, true).bottom, 42);
    expect(readerInsets({...style, 'headerMode': 1, 'footerMode': 1}, screen, true),
        const EdgeInsets.fromLTRB(7, 28, 19, 5));
    expect(readerInsets({'paddingTop': 200}, const Size(640, 200), false).vertical, closeTo(160, .01));
  });

  testWidgets('页脚书名用满进度左侧的宽度并跟随正文字体，分隔线采用阅读页默认色', (tester) async {
    const name = '山海之间没有尽头的长路';
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox(width: 320, height: 640,
      child: ReadingTips(
        style: {'tipHeaderLeft': 0, 'tipHeaderRight': 0, 'tipFooterLeft': 7, 'tipFooterRight': 4,
          'footerPaddingLeft': 16, 'footerPaddingRight': 16},
        book: name, chapter: '卷一', color: Colors.black, fontFamily: 'serif',
        labels: ['1/2', '1/9', '16.7%', '1/9  16.7%'], statusHidden: false,
      ),
    ))));
    final title = tester.getRect(find.text(name));
    expect(title.left, 20);
    expect(title.width, greaterThan(320 / 3));
    expect(title.right, lessThan(tester.getTopLeft(find.text('1/9')).dx));
    expect(tester.getTopRight(find.text('1/9')).dx, 298);
    expect(tester.widget<Text>(find.text(name)).style!.fontFamily, 'serif');
    expect(find.byWidgetPredicate((widget) => widget is Container && widget.decoration is BoxDecoration &&
        (widget.decoration as BoxDecoration).border?.top.color == const Color(0x66666666)), findsOneWidget);
  });

  testWidgets('automatic header follows status bar and footer can be hidden independently', (tester) async {
    Widget view(bool hidden) => MaterialApp(home: Scaffold(body: Padding(
      padding: const EdgeInsets.all(40),
      child: ReadingTips(
        style: {'tipHeaderLeft': 7, 'tipHeaderRight': 11, 'footerMode': hidden ? 1 : 0},
        book: '雪国', chapter: '首章', color: Colors.black,
        labels: const ['1/3', '1/2', '16.7%', '1/2  16.7%'], statusHidden: hidden,
      ),
    )));
    await tester.pumpWidget(view(false));
    expect(find.text('雪国'), findsNothing);
    expect(find.text('首章'), findsOneWidget);
    expect(find.text('1/2  16.7%'), findsOneWidget);
    await tester.pumpWidget(view(true));
    expect(find.text('雪国'), findsOneWidget);
    expect(find.text('1/3'), findsOneWidget);
    expect(find.text('首章'), findsNothing);
  });
}
