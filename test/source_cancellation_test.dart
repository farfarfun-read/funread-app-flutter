import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/change_source.dart';
import 'package:funread_app_flutter/source_reader.dart';

class _Loopback extends HttpOverrides {}

class _WaitingSource extends Fake implements Library {
  _WaitingSource(this.origin, {this.includeValid = false});
  final String origin;
  final bool includeValid;

  @override
  Future<List<Map>> allSources(bool rss) async => [
    for (final path in ['search', if (includeValid) 'valid']) {
      'bookSourceUrl': path == 'search' ? origin : '$origin/valid',
      'bookSourceName': '本地书源', 'enabled': 1, 'searchUrl': '/$path',
      'ruleBookInfo': {'name': 'h1@text', 'author': 'b@text', 'tocUrl': 'a@href'},
      'ruleToc': {'chapterList': 'a', 'chapterName': 'text', 'chapterUrl': 'href'},
      'ruleContent': {'content': 'p@text'},
    },
  ];

  @override
  Future<List<Map>> candidates(String name) async => [{
    'origin': origin, 'bookUrl': '$origin/detail', 'tocUrl': '$origin/toc', 'name': name, 'author': '林舟',
  }];

  @override
  Future<Map> runtimeSource(Map row, {bool session = true}) async => row;

  @override
  Future<int> sourceChapter(int index, int total, String title, List<Map> chapters) async => 0;

  @override
  int sourceWorkers(int count) => count;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late String origin;
  final opened = <String>[], closed = <String>[];
  final replies = <String, String>{};

  setUp(() async {
    final overrides = HttpOverrides.current;
    HttpOverrides.global = _Loopback();
    addTearDown(() => HttpOverrides.global = overrides);
    opened.clear();
    closed.clear();
    replies
      ..clear()
      ..['/ok'] = 'ok';
    final searching = Completer<void>();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    origin = 'http://127.0.0.1:${server.port}';
    server.listen((request) async {
      final path = request.uri.path;
      opened.add(path);
      if (path == '/search' && !searching.isCompleted) searching.complete();
      if (path == '/valid') await searching.future;
      if (replies[path] case final String body) {
        request.response.headers.contentType = ContentType.html;
        request.response.write(body);
        await request.response.close();
        return;
      }
      final socket = await request.response.detachSocket(writeHeaders: false);
      socket.listen((_) {}, onDone: () {
        closed.add(path);
        socket.destroy();
      });
    });
  });

  Future<void> waitFor(bool Function() done, [WidgetTester? tester]) async {
    Future<void> tick() => Future<void>.delayed(const Duration(milliseconds: 10));
    for (var i = 0; i < 300 && !done(); i++) {
      if (tester == null) {
        await tick();
      } else {
        await tester.runAsync(tick);
        await tester.pump(const Duration(milliseconds: 30));
      }
    }
    expect(done(), isTrue, reason: '已连接 $opened，已断开 $closed');
  }

  test('一个来源超时只断开该来源，停止时取消全部并行请求及延迟请求，刷新可复用', () async {
    final group = SourceRequestGroup();
    addTearDown(group.cancel);
    final gate = Completer<void>();
    final delayed = expectLater(group.run(() async {
      await gate.future;
      return sourceDocument('$origin/late');
    }), throwsA(isA<HttpException>()));
    final others = expectLater(group.run(() => Future.wait([
      sourceDocument('$origin/first'), sourceDocument('$origin/second'),
    ])), throwsA(isA<IOException>()));
    final slow = group.run(() => sourceDocument('$origin/slow'), timeout: const Duration(seconds: 1));
    await expectLater(slow, throwsA(isA<TimeoutException>()));
    await waitFor(() => closed.isNotEmpty);
    expect(closed, ['/slow']);
    group.cancel();
    gate.complete();
    await Future.wait([delayed, others]);
    await waitFor(() => closed.length == 3);
    expect(closed, unorderedEquals(['/slow', '/first', '/second']));
    expect((await group.run(() => sourceDocument('$origin/ok'))).$2, 'ok');
    expect(opened, unorderedEquals(['/slow', '/first', '/second', '/ok']));
  });

  test('自动换源在当前章验证成功后立即取消仍等待其他来源的请求', () async {
    replies.addAll({
      '/valid': '<h1>山中来信</h1><b>林舟</b><a href="/toc">目录</a>',
      '/toc': '<a href="/content">第一章</a>',
      '/content': '<p>春风拂面。</p>',
    });
    final db = _WaitingSource(origin, includeValid: true);
    final match = await automaticSource(db, const {
      'type': 8, 'name': '山中来信', 'author': '林舟', 'bookUrl': 'old', 'origin': 'old',
    }, () => true).timeout(const Duration(seconds: 5));
    expect(opened, unorderedEquals(['/search', '/valid', '/toc', '/content']));
    expect(match?.book['origin'], '$origin/valid');
    await waitFor(() => closed.contains('/search'));
  });

  Future<void> showResults(WidgetTester tester, {bool single = false, Library? library}) async {
    await tester.pumpWidget(MaterialApp(home: ChangeSourceResults(
      library: library ?? _WaitingSource(origin), settings: const {'checkAuthor': true},
      save: (_) async {}, manage: () async {}, edit: (_) async => null,
      colors: const {'primary': 0xff111111, 'background': 0xffffffff, 'text': 0xff111111, 'secondary': 0xff666666},
      book: const {'name': '山中来信', 'author': '林舟', 'bookUrl': 'old'},
      chapter: single ? const {'title': '旧章节', 'index': 0} : null,
    )));
    await waitFor(() => find.text('本地书源').evaluate().isNotEmpty, tester);
    await tester.tap(find.text('本地书源'));
    await tester.pump();
  }

  testWidgets('收起单章换源目录会断开等待中的正文请求', (tester) async {
    replies['/toc'] = '<a href="/content">第一章</a>';
    await showResults(tester, single: true);
    await waitFor(() => find.text('第一章').evaluate().isNotEmpty, tester);
    await tester.tap(find.text('第一章'));
    await waitFor(() => opened.contains('/content'), tester);
    await tester.tap(find.bySemanticsLabel('收起目录'));
    await waitFor(() => closed.contains('/content'), tester);
    await tester.pumpAndSettle();
    expect(find.text('第一章'), findsNothing);
    expect(find.text('本地书源'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('返回取消目录，重搜和停止只清理筛选内候选，再次搜索保存新结果', (tester) async {
    const title = '山中来信';
    final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('fr-change-')))!;
    addTearDown(() => root.delete(recursive: true));
    final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
    addTearDown(db.close);
    await tester.runAsync(() async {
      final sample = _WaitingSource(origin);
      await db.importSources(false, false, await sample.allSources(false));
      await db.cacheCandidates(await db.source(false, origin), title, [
        ...await sample.candidates(title),
        {'origin': origin, 'bookUrl': '$origin/other', 'name': title, 'author': '南山'},
      ]);
    });
    await showResults(tester, library: db);
    await waitFor(() => opened.contains('/toc'), tester);
    expect(find.text('加载目录'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await waitFor(() => closed.contains('/toc'), tester);
    await tester.pumpAndSettle();
    expect(find.text('加载目录'), findsNothing);
    await tester.tap(find.byTooltip('刷新'));
    await waitFor(() => opened.contains('/search'), tester);
    await tester.tap(find.byTooltip('停止'));
    await waitFor(() => closed.contains('/search'), tester);
    await tester.pumpAndSettle();
    expect(find.text('本地书源'), findsNothing);
    expect((await tester.runAsync(() => db.candidates(title)))!.single['author'], '南山');
    expect(find.byTooltip('刷新'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    replies['/search'] = '<h1>山中来信</h1><b>林舟</b><a href="/toc">目录</a>';
    await tester.tap(find.byTooltip('刷新'));
    await waitFor(() => find.text('本地书源').evaluate().isNotEmpty, tester);
    final saved = (await tester.runAsync(() => db.candidates(title)))!;
    expect(saved.map((row) => row['bookUrl']), unorderedEquals(['$origin/other', '$origin/search']));
    expect(saved.every((row) => row['time'] is int), isTrue);
  });
}
