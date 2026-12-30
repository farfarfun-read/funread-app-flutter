import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/document.dart' show ReaderDocument;
import 'package:funread_app_flutter/source_debug.dart';
import 'package:funread_app_flutter/source_reader.dart' show DebugPage;

void main() {
  Future<void> option(WidgetTester tester, String label) async {
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('四种书源源码使用当前调试结果，刷新发现重新加载，帮助使用本地文档', (tester) async {
    var loads = 0, requests = 0;
    await tester.pumpWidget(MaterialApp(home: SourceDebugScreen(
      book: true, keyword: '星',
      refresh: () async => {'空项': ' ', '推荐': '/${++loads}'},
      scan: () async => null, link: (_) => fail('查看源码不应访问链接'),
      run: (key, raw, capture) {
        requests++;
        for (final page in DebugPage.values) {
          capture.pages[page] = '<script>${page.name}</script>';
        }
        return Stream.value('完成 $key');
      },
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('推荐::/1'));
    await tester.pumpAndSettle();
    expect(find.text('完成 推荐::/1'), findsOneWidget);
    for (final (label, page) in [('搜索源码', 'search'), ('书籍源码', 'book'), ('目录源码', 'toc'), ('正文源码', 'content')]) {
      await option(tester, label);
      expect(find.text('html'), findsOneWidget);
      expect(tester.widget<SelectableText>(find.byType(SelectableText)).data, '<script>$page</script>');
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
    }
    await option(tester, '刷新发现');
    expect(find.text('推荐::/2'), findsOneWidget);
    expect(find.text('完成 推荐::/1'), findsNothing);
    await option(tester, '目录源码');
    expect(tester.widget<SelectableText>(find.byType(SelectableText)).data, '');
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    await option(tester, '帮助');
    final help = tester.widget<ReaderDocument>(find.byType(ReaderDocument));
    expect(help.content, contains('书源调试'));
    expect(help.markdown, isTrue);
    expect(requests, 1);
  });

  testWidgets('发现异常显示于调试页，后续过期结果不会覆盖新日志', (tester) async {
    final pending = Completer<Map<String, String>>();
    var first = true;
    await tester.pumpWidget(MaterialApp(home: SourceDebugScreen(
      book: true, keyword: '雪',
      refresh: () async {
        if (!first) return pending.future;
        first = false;
        return {'ERROR:': '配置无效'};
      },
      scan: () async => null, link: (_) {},
      run: (key, raw, capture) => Stream.value('完成 $key'),
    )));
    await tester.pumpAndSettle();
    expect(find.text('获取发现出错\n配置无效'), findsOneWidget);
    await option(tester, '刷新发现');
    await tester.tap(find.text('雪'));
    pending.complete({'ERROR:': '过期异常'});
    await tester.pumpAndSettle();
    expect(find.text('完成 雪'), findsOneWidget);
    expect(find.textContaining('过期异常'), findsNothing);
  });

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
          run: (key, raw, capture) {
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
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: SourceDebugScreen(
          book: false,
          keyword: '',
          choices: const {},
          run: (_, _, capture) {
            calls++;
            capture.pages[DebugPage.list] = '<feed>本次列表</feed>';
            capture.pages[DebugPage.content] = '<main>本次正文</main>';
            return Stream.value('订阅结果');
          },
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
    expect(find.text('搜索源码'), findsNothing);
    expect(find.text('刷新发现'), findsNothing);
    await tester.tap(find.text('列表源码'));
    await tester.pumpAndSettle();
    expect(find.text('Html'), findsOneWidget);
    expect(tester.widget<SelectableText>(find.byType(SelectableText)).data, '<feed>本次列表</feed>');
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    await option(tester, '正文源码');
    expect(tester.widget<SelectableText>(find.byType(SelectableText)).data, '<main>本次正文</main>');
    expect(calls, 1);
  });
}
