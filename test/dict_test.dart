import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/dict.dart';

const _colors = {
  'background': 0xffffffff, 'primary': 0xff111111, 'accent': 0xff2244ff,
  'text': 0xff111111, 'secondary': 0xff555555,
};

void main() {
  testWidgets('窄屏查词框两侧保留 16dp，两个标签平分，短释义垂直居中', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: DictPanel(
      colors: _colors, word: '，', rules: const [{'name': '百度汉语'}, {'name': '海词中文'}],
      lookup: (_, _) async => '<b>停顿符号</b><a href="https://dict.example.org">详解</a>',
    )));
    await tester.pumpAndSettle();
    final bar = tester.widget<TabBar>(find.byType(TabBar));
    expect(bar.unselectedLabelColor, const Color(0xa6000000));
    expect(bar.labelStyle?.letterSpacing, 0);
    expect(tester.getRect(find.byType(TabBar)), const Rect.fromLTWH(16, 258, 288, 48));
    expect(tester.getCenter(find.text('百度汉语')).dx, 88);
    expect(tester.getCenter(find.text('海词中文')).dx, 232);
    final definition = find.textContaining('停顿符号', findRichText: true);
    expect(tester.getTopLeft(definition).dx, 32);
    expect(tester.getCenter(definition).dy, closeTo(352, 1));
  });

  for (final count in [0, 4, 5]) {
    testWidgets('查词启用 $count 个标签，切换与返回会终止在途查询，迟到结果不能覆盖', (tester) async {
      final pending = <Completer<String>>[];
      final closed = <int>[];
      final links = <Uri>[];
      await tester.pumpWidget(MaterialApp(home: DictPanel(
        colors: _colors, word: '雪&月',
        rules: [for (var i = 0; i < count; i++) {'name': '字典$i', 'order': i}],
        lookup: (rule, word) {
          expect(word, '雪&月');
          final index = rule['order'] as int;
          expect(index, pending.length);
          final request = Completer<String>();
          pending.add(request);
          final void Function(VoidCallback) register = Zone.current[#cancelSourceRequest];
          register(() => closed.add(index));
          return request.future;
        },
        open: (uri) async => links.add(uri),
      )));
      await tester.pump();
      if (count == 0) {
        expect(pending, isEmpty);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.text('请在规则管理中启用词典'), findsOneWidget);
        return;
      }
      final bar = tester.widget<TabBar>(find.byType(TabBar));
      expect(bar.isScrollable, count > 4);
      expect(bar.labelColor, const Color(0xff111111));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(pending, hasLength(1));
      await tester.tap(find.text('字典0'));
      await tester.tap(find.text('字典1'));
      await tester.pump();
      expect(pending, hasLength(2));
      expect(closed, [0]);
      pending[1].complete('<a href="https://example.org/word">更多</a><br><b>雪花</b>');
      pending[0].complete('过期');
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.textContaining('过期', findRichText: true), findsNothing);
      final definition = find.textContaining('雪花', findRichText: true);
      expect(definition, findsOneWidget);
      final link = find.textContaining('更多', findRichText: true);
      await tester.tapAt(tester.getTopLeft(link) + const Offset(8, 10));
      await tester.pump();
      expect(links, [Uri.parse('https://example.org/word')]);
      await tester.tap(find.text('字典2'));
      await tester.pump();
      pending[2].completeError(const FormatException('private-query'));
      await tester.pumpAndSettle();
      expect(find.textContaining('private-query'), findsNothing);
      expect(find.textContaining('查词失败'), findsOneWidget);
      await tester.tap(find.text('字典3'));
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      expect(closed, contains(3));
      pending[3].complete('已关闭');
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  }
}
