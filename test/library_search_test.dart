import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_sources.dart';

class _Loopback extends HttpOverrides {}

const _colors = {
  'primary': 0xff1255aa, 'background': 0xffffffff, 'text': 0xff222222, 'secondary': 0xff555555,
};

class _Books extends Fake implements Library {
  final saved = <String>[];
  final pendingSources = Completer<List<Map>>();
  bool cleared = false;
  Map? removed;

  @override
  Future<List<Map>> search(String text) async => text == '雪' ? [{'name': '雪山', 'bookUrl': 'local'}] : [];

  @override
  Future<List<Map>> history({bool recent = false, String query = ''}) async =>
      !cleared && removed == null && '旧词'.contains(query) ? [{'word': '旧词', 'usage': 3, 'lastUseTime': 4}] : [];

  @override
  Future<void> deleteHistory(Map row) async => removed = row;

  @override
  Future<void> clearHistory() async => cleared = true;

  @override
  Future<void> saveQuery(String term) async => saved.add(term);

  @override
  Future<List<Map>> allSources(bool rss) => pendingSources.future;
}

void main() {
  testWidgets('搜索立即缓存、触底翻页、停止会断开请求，发现失败重试同一页并识别重复结果', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final overrides = HttpOverrides.current;
    HttpOverrides.global = _Loopback();
    addTearDown(() => HttpOverrides.global = overrides);
    final calls = <String>[];
    var disconnected = false;
    final server = (await tester.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final path = request.uri.path;
        calls.add(path);
        final response = request.response;
        if (path == '/search/2') {
          final socket = await response.detachSocket(writeHeaders: false);
          socket.listen((_) {}, onDone: () {
            disconnected = true;
            socket.destroy();
          });
          return;
        }
        response.headers.contentType = ContentType.html;
        if (path == '/search/1') {
          for (var i = 0; i < 12; i++) {
            response.write('<a href="/snow/$i">雪山$i</a>');
          }
          response.write('<a href="/dropped">月</a>');
        } else if (path == '/explore/1' && calls.where((item) => item == path).length == 1) {
          response.statusCode = HttpStatus.serviceUnavailable;
        } else {
          response.write('<a href="/moon">月</a>');
        }
        await response.close();
      });
      return server;
    }))!;
    addTearDown(() => server.close(force: true));
    final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('fr-search-')))!;
    addTearDown(() => root.delete(recursive: true));
    final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
    addTearDown(db.close);
    db.precisionSearch = true;
    final origin = 'http://127.0.0.1:${server.port}';
    final source = (await tester.runAsync(() async {
      await db.importSources(false, false, [{
        'bookSourceName': '本地书源', 'bookSourceUrl': origin, 'searchUrl': '/search/{{page}}',
        'exploreUrl': '发现::/explore/{{page}}',
        'ruleSearch': {'bookList': 'a', 'bookUrl': 'href', 'name': 'text'},
      }]);
      return db.source(false, origin);
    }))!;
    Future<void> waitFor(bool Function() ready) async {
      for (var i = 0; i < 300 && !ready(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(ready(), isTrue, reason: '请求顺序 $calls');
    }
    await tester.pumpWidget(MaterialApp(home: OnlineSearch(
      library: db, read: (_) async {}, term: '雪', colors: _colors,
    )));
    await waitFor(() => find.byTooltip('下一页').evaluate().isNotEmpty);
    expect(find.text('雪山0'), findsOneWidget);
    expect((await tester.runAsync(() => db.candidates('雪山0')))!.single['bookUrl'], '$origin/snow/0');
    expect(await tester.runAsync(() => db.candidates('月')), isEmpty);
    await tester.drag(find.byType(ListView), const Offset(0, -105));
    await tester.pumpAndSettle();
    final position = tester.getTopLeft(find.text('雪山3'));
    await tester.tap(find.byType(TextField));
    await waitFor(() => find.text('搜索历史').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.text('雪山3'), findsNothing);
    expect(find.byTooltip('下一页'), findsNothing);
    expect(find.byTooltip('搜索'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('搜索历史'), findsNothing);
    expect(find.byTooltip('搜索'), findsNothing);
    expect(tester.getTopLeft(find.text('雪山3')), position);
    expect(calls, ['/search/1']);
    await tester.drag(find.byType(ListView), const Offset(0, -1600));
    await waitFor(() => calls.contains('/search/2'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip('停止'));
    await waitFor(() => disconnected);
    await tester.pumpAndSettle();
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.textContaining('读取失败'), findsNothing);
    await tester.pumpWidget(MaterialApp(home: OnlineSearch(
      key: const ValueKey('explore'), library: db, read: (_) async {},
      source: source, path: '/explore/{{page}}',
    )));
    await waitFor(() => find.textContaining('加载失败').evaluate().isNotEmpty);
    await tester.tap(find.textContaining('加载失败'));
    await tester.pumpAndSettle();
    expect(find.textContaining('503'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await waitFor(() => find.text('我是有底线的').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.text('月'), findsOneWidget);
    expect((await tester.runAsync(() => db.candidates('月')))!.single['bookUrl'], '$origin/moon');
    expect(calls, ['/search/1', '/search/2', '/explore/1', '/explore/1', '/explore/2']);
    expect((await tester.runAsync(() => db.history()))!.single['usage'], 1);
  });

  testWidgets('输入框有焦点时返回先收起输入，清除关键词会重新聚焦，再次返回可退出', (tester) async {
    final db = _Books();
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(
      onPressed: () => Navigator.push<void>(context, MaterialPageRoute(
        builder: (_) => OnlineSearch(library: db, read: (_) async {}, colors: _colors),
      )), child: const Text('进入搜索'),
    ))));
    await tester.tap(find.text('进入搜索'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.enterText(find.byType(TextField), '雪');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('雪山'), findsOneWidget);
    expect(find.byTooltip('搜索'), findsNothing);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(find.byTooltip('清除'));
    await tester.pumpAndSettle();
    expect(find.text('旧词'), findsOneWidget);
    expect(find.byTooltip('搜索'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('旧词'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('进入搜索'), findsOneWidget);
    expect(db.saved, isEmpty);
  });

  testWidgets('长按历史只删除对应的记录，不触发网络搜索或清空全部', (tester) async {
    final db = _Books();
    await tester.pumpWidget(MaterialApp(home: OnlineSearch(
      library: db, read: (_) async {}, colors: _colors,
    )));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('旧词'));
    await tester.pumpAndSettle();
    expect(find.text('旧词'), findsNothing);
    expect(db.removed, {'word': '旧词', 'usage': 3, 'lastUseTime': 4});
    expect(db.saved, isEmpty);
    expect(db.cleared, isFalse);
  });

  testWidgets('输入中文书名后点搜索按钮就提交，等待书源时显示进度，无可用书源明确提示', (tester) async {
    final db = _Books();
    await tester.pumpWidget(MaterialApp(home: OnlineSearch(
      library: db, read: (_) async {}, colors: _colors,
    )));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), ' 青春 ');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('搜索'));
    await tester.pump();
    expect(db.saved, ['青春']);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.byTooltip('停止'), findsOneWidget);
    expect(find.text('搜索历史'), findsNothing);
    db.pendingSources.complete([]);
    await tester.pumpAndSettle();
    expect(find.textContaining('请先导入并启用带搜索规则的书源'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.byType(FloatingActionButton), findsNothing);
  });

  testWidgets('输入只查书架和历史，提交后再查书源，编辑后忽略旧请求', (tester) async {
    final db = _Books();
    String? opened;
    await tester.pumpWidget(MaterialApp(home: OnlineSearch(
      library: db, read: (url) async => opened = url, colors: _colors,
    )));
    await tester.pumpAndSettle();
    expect(find.text('旧词'), findsOneWidget);
    await tester.tap(find.text('清除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('是'));
    await tester.pumpAndSettle();
    expect(find.text('旧词'), findsNothing);
    final field = find.byType(TextField);
    await tester.enterText(field, '雪');
    await tester.pumpAndSettle();
    await tester.tap(find.text('雪山'));
    expect(opened, 'local');
    expect(db.saved, isEmpty);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(db.saved, ['雪']);
    await tester.enterText(field, '海');
    db.pendingSources.complete([]);
    await tester.pumpAndSettle();
    expect(find.text('搜索历史'), findsOneWidget);
    expect(find.textContaining('读取失败'), findsNothing);
    expect(db.saved, ['雪']);
  });
}
