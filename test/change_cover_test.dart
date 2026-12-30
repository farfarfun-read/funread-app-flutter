import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/change_cover.dart';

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
