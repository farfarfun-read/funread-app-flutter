import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/reading_tips.dart';

void main() {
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
