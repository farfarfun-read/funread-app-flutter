import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_sources.dart';
import 'package:funread_app_flutter/reader_form.dart';
import 'package:funread_app_flutter/source_debug.dart';
import 'package:funread_app_flutter/source_fields.dart';
import 'package:funread_app_flutter/source_session.dart';

Future<void> _wait(WidgetTester tester, Finder target, {bool absent = false}) async {
  for (var i = 0; i < 140 && target.evaluate().isEmpty != absent; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(target, absent ? findsNothing : findsOneWidget);
  await tester.pumpAndSettle();
}

Future<void> _menu(WidgetTester tester, String label) async {
  await tester.tap(find.byTooltip('更多菜单'));
  await tester.pumpAndSettle();
  final item = find.widgetWithText(PopupMenuItem<String>, label);
  await tester.ensureVisible(item);
  await tester.pumpAndSettle();
  await tester.tap(item);
  await tester.pumpAndSettle();
}

void main() {
  const old = 'https://old.invalid', moved = 'https://new.invalid', taken = 'https://taken.invalid';
  const link = 'https://old.invalid/article';

  testWidgets('原样保存、返回和只调试都不要求换源面板重新搜索', (tester) async {
    final dir = (await tester.runAsync(() => Directory.systemTemp.createTemp('editor-return-')))!;
    addTearDown(() => dir.delete(recursive: true));
    final db = (await tester.runAsync(() => Library.open(dir.path, 'zh_CN')))!;
    addTearDown(db.close);
    final row = (await tester.runAsync(() async {
      await db.reviewSources(false, [
        [null, {'bookSourceUrl': old, 'bookSourceName': '原始书源'}],
      ]);
      return db.source(false, old);
    }))!;
    final results = <String?>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => Row(children: [
      for (final debug in [false, true]) TextButton(
        onPressed: () async => results.add(await editLibrarySource(context, db, false, row: row, debugOnly: debug)),
        child: Text(debug ? '仅调试' : '编辑'),
      ),
    ])))));
    for (final action in ['保存', '返回', '仅调试']) {
      final debug = action == '仅调试';
      await tester.tap(find.text(debug ? action : '编辑'));
      final panel = find.byType(debug ? SourceDebugScreen : SourceFieldsPanel);
      await _wait(tester, panel);
      if (action == '保存') {
        await tester.tap(find.byTooltip('保存'));
      } else {
        await tester.binding.handlePopRoute();
      }
      await _wait(tester, panel, absent: true);
    }
    expect(results, [null, null, null]);
    expect(await tester.runAsync(() => db.source(false, old)), row);
  });

  testWidgets('新建书源先保存再搜索，返回时其他页面已变更会拒绝覆盖并保留当前草稿', (tester) async {
    final dir = (await tester.runAsync(() => Directory.systemTemp.createTemp('editor-create-')))!;
    addTearDown(() => dir.delete(recursive: true));
    final db = (await tester.runAsync(() => Library.open(dir.path, 'zh_CN')))!;
    addTearDown(db.close);
    Map? scope;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () => editLibrarySource(context, db, false, search: (source) async { scope = source; }),
      child: const Text('新建'),
    )))));
    await tester.tap(find.text('新建'));
    final name = find.byKey(const ValueKey((0, 'bookSourceName')));
    await _wait(tester, name);
    await tester.tap(find.byTooltip('调试'));
    await _wait(tester, find.textContaining('名称和 URL 不能为空'));
    expect(await tester.runAsync(() => db.allSources(false)), isEmpty);
    await tester.enterText(name, '草稿');
    await tester.enterText(find.byKey(const ValueKey((0, 'bookSourceUrl'))), old);
    await _menu(tester, '搜索');
    for (var i = 0; i < 100 && scope == null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(scope, await tester.runAsync(() => db.source(false, old)));
    await tester.runAsync(() => db.editSource(false, scope!, {...scope!, 'bookSourceName': '外部修改'}));
    await tester.enterText(name, '未提交');
    await tester.tap(find.byTooltip('保存'));
    await _wait(tester, find.textContaining('来源已变更'));
    expect(find.text('未提交'), findsOneWidget);
    expect((await tester.runAsync(() => db.source(false, old)))!['bookSourceName'], '外部修改');
  });

  for (final rss in [false, true]) {
    final key = rss ? 'sourceUrl' : 'bookSourceUrl', name = rss ? 'sourceName' : 'bookSourceName';
    final urlInput = find.byKey(ValueKey((0, key))), nameInput = find.byKey(ValueKey((0, name)));

    testWidgets('编辑地址冲突保留草稿，设置变量前保存来源，再次保存使用最新快照 rss=$rss', (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final dir = (await tester.runAsync(() => Directory.systemTemp.createTemp('source-editor-')))!;
      addTearDown(() => dir.delete(recursive: true));
      final db = (await tester.runAsync(() => Library.open(dir.path, 'zh_CN')))!;
      addTearDown(db.close);
      final row = (await tester.runAsync(() async {
        await db.reviewSources(rss, [
          [null, {key: old, name: '当前来源', 'loginUrl': '/login', 'lastUpdateTime': 42}],
          [null, {key: taken, name: '另一来源'}],
        ]);
        final current = await db.source(rss, old);
        if (rss) {
          await db.saveArticles(current, '', [
            {'origin': old, 'link': link, 'title': '标题', 'sort': '', 'group': '文章', 'read': false},
          ]);
          await db.articleContent(current, link, '正文');
          await db.starArticle(old, link);
          await db.readArticle(link, '标题');
        }
        await db.saveVariable(old, '', '旧变量');
        return current;
      }))!;
      await saveSession(row, 'sid=synthetic');
      final results = <String?>[];
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () async => results.add(await editLibrarySource(context, db, rss, row: row)),
        child: const Text('编辑'),
      )))));
      await tester.tap(find.text('编辑'));
      await _wait(tester, urlInput);
      await _menu(tester, '登录');
      await _wait(tester, find.text('登录到来源'));
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(await tester.runAsync(() => db.source(rss, old)), row);
      expect(await sourceCookie({...row, #session: true}, Uri.parse(old)), 'sid=synthetic');
      await _menu(tester, '清除 Cookie');
      expect(await sourceCookie({...row, #session: true}, Uri.parse(old)), isNull);
      await tester.enterText(urlInput, taken);
      await tester.tap(find.byTooltip('保存'));
      await _wait(tester, find.textContaining('新地址已有来源'));
      expect(tester.widget<TextField>(urlInput).controller!.text, taken);
      expect(await tester.runAsync(() => db.source(rss, old)), row);
      expect(await tester.runAsync(() => db.sourceVariable(old)), '旧变量');
      await tester.enterText(urlInput, moved);
      await _menu(tester, '设置源变量');
      await _wait(tester, find.byType(ReaderForm));
      expect(await tester.runAsync(() => db.findSource(rss, old)), isNull);
      expect(await tester.runAsync(() => db.sourceVariable(old)), '');
      final snapshot = (await tester.runAsync(() => db.source(rss, moved)))!;
      expect(snapshot[name], '当前来源');
      expect(snapshot['lastUpdateTime'], greaterThan(row['lastUpdateTime']));
      if (rss) {
        expect(await tester.runAsync(() => db.article(old, link)), isNull);
        expect(await tester.runAsync(() => db.favorite(old, link)), isNull);
        expect((await tester.runAsync(() => db.article(moved, link)))!['content'], '正文');
        expect((await tester.runAsync(() => db.favorite(moved, link)))!['content'], '正文');
        expect((await tester.runAsync(() => db.articles(moved, '')))!.single['read'], isTrue);
      }
      await tester.enterText(find.byType(TextFormField), '新变量');
      await tester.tap(find.byTooltip('保存').last);
      await _wait(tester, find.byType(ReaderForm), absent: true);
      await tester.enterText(nameInput, '再次编辑');
      await tester.tap(find.byTooltip('保存'));
      await _wait(tester, find.byType(SourceFieldsPanel), absent: true);
      expect(results, [moved]);
      expect((await tester.runAsync(() => db.source(rss, moved)))![name], '再次编辑');
      expect((await tester.runAsync(() => db.source(rss, taken)))![name], '另一来源');
      expect(await tester.runAsync(() => db.sourceVariable(moved)), '新变量');
    });
  }
}
