import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/source_debug.dart';

void main() {
  testWidgets('debug shortcuts clear stale logs and preserve live links', (tester) async {
    const url = 'https://a.example';
    final calls = <(String, bool)>[];
    final links = <String>[];
    final live = StreamController<String>();
    await tester.pumpWidget(
      MaterialApp(
        home: SourceDebugScreen(
          book: true,
          keyword: '雪',
          choices: const {'分类': '/a', '科幻': '/b'},
          scan: () async => url,
          link: links.add,
          run: (key, raw) {
            calls.add((key, raw));
            return raw ? live.stream : Stream.value('完成');
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.longPress(find.text('分类::/a'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('科幻'));
    await tester.pumpAndSettle();
    expect(calls.last, ('科幻::/b', false));
    final field = find.byType(TextField);
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.text('雪'));
    await tester.pumpAndSettle();
    expect(calls.last, ('雪', false));
    await tester.enterText(field, url);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('++https'));
    await tester.pumpAndSettle();
    expect(calls.last, ('++$url', false));
    await tester.enterText(field, '--$url');
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('--https://www.zhaishuyuan.com'));
    await tester.pumpAndSettle();
    expect(calls.last, ('--$url', false));
    await tester.tap(find.byTooltip('扫码'));
    await tester.pumpAndSettle();
    expect(calls.last, (url, false));
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('网页源码'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(calls.last, (url, true));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    live.add(url);
    await live.close();
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    final link = find.descendant(of: find.byType(SelectionArea), matching: find.text(url));
    await tester.tapAt(tester.getTopLeft(link) + const Offset(8, 8));
    expect(links, [url]);
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('停止并清空'));
    await tester.pumpAndSettle();
    expect(link, findsNothing);
  });
  testWidgets('feed debugger starts without a search field', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SourceDebugScreen(
          book: false,
          keyword: '',
          choices: const {},
          run: (_, _) => Stream.value('订阅结果'),
          scan: () async => null,
          link: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('调试'), findsOneWidget);
    expect(find.text('订阅结果'), findsOneWidget);
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.text('列表源码'), findsOneWidget);
    expect(find.text('重新调试'), findsOneWidget);
  });
}
