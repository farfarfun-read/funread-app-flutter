import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/change_cover.dart';
import 'package:funread_app_flutter/photo.dart' show PhotoPanel;

import 'cover_fixture.dart';

class _Loopback extends HttpOverrides {}

class _Books extends Fake implements Library {
  final pending = Completer<List<Map>>();
  int searched = 0;
  int cached = 3;

  @override
  Future<List<Map>> candidates(String name) async => [
    for (var i = 1; i <= cached; i++) {
      'name': name, 'author': '林', 'bookUrl': 'book$i', 'coverUrl': 'cover$i',
      'origin': 'origin$i', 'originName': '来源$i',
    },
    {'name': name, 'author': '其他', 'coverUrl': 'wrong', 'originName': '同名不同作者'},
    {'name': name, 'author': '林', 'coverUrl': '', 'originName': '缺图'},
  ];

  @override
  Future<List<Map>> allSources(bool rss) {
    searched++;
    return pending.future;
  }

  @override
  int sourceWorkers(int count) => count;

  @override
  Future<Map> runtimeSource(Map row, {bool session = true}) async => row;
}

void main() {
  const book = {'name': '雪', 'author': '作者：林 著'};
  const colors = {'accent': 0xff333333, 'background': 0xffffffff, 'text': 0xff111111, 'primary': 0xff000000};
  Widget cover(Map row) => SizedBox.expand(key: ValueKey<String>(row['coverUrl']));

  testWidgets('三列封面按像素截断高度，复用同作者缓存，停止后忽略迟到请求', (tester) async {
    final db = _Books();
    final first = find.byKey(const ValueKey('use_default_cover'));
    final fourth = find.byKey(const ValueKey('cover3'));
    Future<void> showGrid(double width, double density) async {
      await tester.pumpWidget(MaterialApp(home: MediaQuery(
        data: MediaQueryData(devicePixelRatio: density),
        child: Center(child: SizedBox(width: width, height: 420, child: ChangeCoverGrid(
          library: db, book: book, colors: colors, cover: cover,
        ))),
      )));
      await tester.pumpAndSettle();
    }
    await showGrid(288, 1);
    expect(tester.getSize(first), const Size(72, 100));
    for (final image in [first, fourth]) {
      final clip = find.ancestor(of: image, matching: find.byType(ClipRRect)).first;
      expect(tester.widget<ClipRRect>(clip).borderRadius, BorderRadius.circular(8));
    }
    expect(tester.getTopLeft(find.text('默认封面')).dy - tester.getBottomLeft(first).dy, 11);
    expect(tester.getTopLeft(fourth).dy - tester.getTopLeft(first).dy, 152);
    expect(find.text('同名不同作者'), findsNothing);
    expect(find.text('缺图'), findsNothing);
    await showGrid(288, 2);
    expect(tester.getSize(first), const Size(72, 100.5));
    await showGrid(312, 1);
    expect(tester.getSize(first), const Size(80, 112));
    expect(tester.getTopLeft(fourth).dx, tester.getTopLeft(first).dx);
    expect(db.searched, 0);
    await tester.tap(find.byTooltip('刷新'));
    await tester.pump();
    expect(fourth, findsNothing);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.tap(find.byTooltip('停止'));
    db.pending.complete([{'enabled': 1, 'searchUrl': 'url', 'ruleSearch': {'coverUrl': 'img'}}]);
    await tester.pumpAndSettle();
    expect(find.byTooltip('刷新'), findsOneWidget);
    expect(find.text('默认封面'), findsOneWidget);
    expect(db.searched, 1);
  });

  testWidgets('封面原图预览和封面换源使用相同边距，保留状态栏与导航栏空间', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetPadding);
    final db = _Books();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => Column(children: [
      TextButton(onPressed: () => showCoverPhoto(context, colors, Future.value(coverFixture()['image'] as Uint8List)),
          child: const Text('原图')),
      TextButton(onPressed: () => chooseCover(context, db, book, colors, cover), child: const Text('换封面')),
    ])))));
    for (final (button, panel) in [('原图', PhotoPanel), ('换封面', ChangeCoverGrid)]) {
      await tester.tap(find.text(button));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.getRect(find.byType(panel)), const Rect.fromLTWH(16, 40, 288, 560));
      final shape = tester.widget<Dialog>(find.byType(Dialog)).shape as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(2));
      await tester.tapAt(const Offset(8, 200));
      await tester.pumpAndSettle();
      expect(find.byType(panel), findsNothing);
    }
  });

  testWidgets('停止和关闭封面换源会断开等待中的 HTTP 请求', (tester) async {
    final overrides = HttpOverrides.current;
    HttpOverrides.global = _Loopback();
    addTearDown(() => HttpOverrides.global = overrides);
    var opened = 0, closed = 0;
    final server = (await tester.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final socket = await request.response.detachSocket(writeHeaders: false);
        opened++;
        socket.listen((_) {}, onDone: () {
          closed++;
          socket.destroy();
        });
      });
      return server;
    }))!;
    addTearDown(() => server.close(force: true));
    final db = _Books()..cached = 0;
    db.pending.complete([{
      'bookSourceUrl': 'http://127.0.0.1:${server.port}', 'bookSourceName': '本地', 'enabled': 1,
      'searchUrl': '/search', 'ruleSearch': {'bookList': 'a', 'name': 'text', 'coverUrl': 'img@src'},
    }]);
    Future<void> waitFor(bool Function() done) async {
      for (var i = 0; i < 200 && !done(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(done(), isTrue, reason: '已连接 $opened，已断开 $closed');
    }
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(
      onPressed: () => chooseCover(context, db, book, colors, cover), child: const Text('换封面'),
    ))));
    await tester.tap(find.text('换封面'));
    await waitFor(() => opened == 1);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.byTooltip('停止'));
    await waitFor(() => closed == 1);
    await tester.tap(find.byTooltip('刷新'));
    await waitFor(() => opened == 2);
    await tester.binding.handlePopRoute();
    await waitFor(() => closed == 2);
    await tester.pumpAndSettle();
    expect(find.text('换封面'), findsOneWidget);
  });

  testWidgets('选择来源或默认封面只返回对应地址，单条匹配缓存自动重搜', (tester) async {
    final db = _Books();
    String? picked;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () async => picked = await chooseCover(context, db, book, colors, cover),
      child: const Text('换封面'),
    )))));
    await tester.tap(find.text('换封面'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('来源2'));
    await tester.pumpAndSettle();
    expect(picked, 'cover2');
    db.cached = 1;
    db.pending.complete([]);
    await tester.tap(find.text('换封面'));
    await tester.pumpAndSettle();
    expect(db.searched, 1);
    expect(find.text('来源1'), findsNothing);
    await tester.tap(find.text('默认封面'));
    await tester.pumpAndSettle();
    expect(picked, 'use_default_cover');
  });
}
