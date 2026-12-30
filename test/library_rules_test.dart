import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_rules.dart';

const _colors = {
  'text': 0xff212121, 'accent': 0xff105ffa, 'primary': 0xff2435c8,
  'background': 0xfff6f7fb, 'secondary': 0xff737373,
};

Future<Library> _library(WidgetTester tester) async {
  final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('reader-rules-')))!;
  addTearDown(() => root.delete(recursive: true));
  final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
  addTearDown(db.close);
  await tester.runAsync(() async {
    await db.seedToc();
    final rules = await db.rules('txtTocRules');
    await db.changeRules(true, rules.skip(3).toList(), null);
  });
  return db;
}

Future<void> _waitFor(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(done(), isTrue);
}

Widget _rules(Library db, {String? active, int tab = 1}) => LibraryRules(
  library: db, initialTab: tab, importRules: (_, _) async {}, help: (_) async {},
  colors: _colors, selectedRule: active,
);

void main() {
  for (final (tab, kind) in ['替换', 'TXT', '字典'].indexed) {
    testWidgets('$kind 规则单行删除提示名称，取消保留勾选，批量仅删除勾选行', (tester) async {
      final db = await _library(tester);
      if (tab != 1) {
        await tester.runAsync(() => db.importRules(tab == 0 ? 'replaceRule' : 'dictRule', [
          for (final name in ['甲', '乙', '丙'])
            {'name': name, if (tab == 0) 'pattern': name else ...{'urlRule': 'https://test.invalid', 'showRule': 'body'}},
        ]));
      }
      Future<List> rows() => tab == 0 ? db.replacements() : db.rules(tab == 1 ? 'txtTocRules' : 'dictRules');
      final initial = (await tester.runAsync(rows))!;
      final name = initial.first['name'];
      await tester.pumpWidget(MaterialApp(theme: ThemeData(useMaterial3: false), home: _rules(db, tab: tab)));
      await _waitFor(tester, () => find.text(name).evaluate().isNotEmpty);
      Future<void> tap(Finder item) async {
        await tester.tap(item);
        await tester.pumpAndSettle();
      }
      await tap(find.text(name));
      final row = find.ancestor(of: find.text(name), matching: find.byType(ReorderableDelayedDragStartListener));
      if (tab == 2) {
        await tap(find.descendant(of: row, matching: find.byTooltip('删除')));
      } else {
        await tap(find.descendant(of: row, matching: find.byTooltip('更多选项')));
        await tap(find.widgetWithText(PopupMenuItem<String>, '删除'));
      }
      expect(find.text('是否确认删除？\n$name'), findsOneWidget);
      await tap(find.text('否'));
      expect(find.text('全选（1/3）'), findsOneWidget);
      await tester.tap(find.text('删除'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      if (tab == 2) {
        expect(find.byType(AlertDialog), findsNothing);
      } else {
        expect(find.text('是否确认删除？'), findsOneWidget);
        await tester.tap(find.text('是'));
      }
      await _waitFor(tester, () => find.text('全选（0/2）').evaluate().isNotEmpty);
      expect((await tester.runAsync(rows))!.map((row) => row['id']), initial.skip(1).map((row) => row['id']));
    });
  }

  testWidgets('阅读页长按拖动 TXT 规则，从 1 重新编号并按规则 ID 保留选择', (tester) async {
    final db = await _library(tester);
    final rows = (await tester.runAsync(() => db.rules('txtTocRules')))!;
    final primary = find.text(rows.first['name']), second = find.text(rows[1]['name']);
    String? result;
    await tester.pumpWidget(MaterialApp(theme: ThemeData(useMaterial3: false), home: Builder(
      builder: (context) => TextButton(
        onPressed: () async {
          result = await showDialog<String>(context: context, builder: (_) => Dialog(
            child: SizedBox(width: 256, height: 441, child: _rules(db, active: rows.first['rule'])),
          ));
        },
        child: const Text('选择目录规则'),
      ),
    )));
    await tester.tap(find.text('选择目录规则'));
    await tester.pump();
    await _waitFor(tester, () => primary.evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('确认')).dx - tester.getCenter(find.text('取消')).dx, 68);
    final start = tester.getCenter(primary);
    final step = tester.getCenter(second).dy - start.dy;
    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 650));
    await gesture.moveBy(const Offset(0, 5));
    await tester.pump();
    await gesture.moveBy(Offset(0, step * .8));
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await _waitFor(tester, () => primary.evaluate().isNotEmpty && second.evaluate().isNotEmpty &&
        tester.getCenter(primary).dy > tester.getCenter(second).dy);
    final moved = (await tester.runAsync(() => db.rules('txtTocRules')))!;
    expect(moved.map((r) => r['id']), [rows[1]['id'], rows.first['id'], rows.last['id']]);
    expect(moved.map((r) => r['order']), [1, 2, 3]);
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(result, rows.first['rule']);
  });

  testWidgets('规则管理的 TXT 置顶和置底修改正确表，拒绝使用此前打开的规则顺序', (tester) async {
    final db = await _library(tester);
    final rows = (await tester.runAsync(() => db.rules('txtTocRules')))!;
    final first = find.text(rows.first['name']), last = find.text(rows.last['name']);
    await tester.pumpWidget(MaterialApp(theme: ThemeData(useMaterial3: false), home: _rules(db)));
    await _waitFor(tester, () => last.evaluate().isNotEmpty);
    Future<void> move(String name) async {
      final item = find.ancestor(of: first, matching: find.byType(ReorderableDelayedDragStartListener));
      await tester.tap(find.descendant(of: item, matching: find.byTooltip('更多选项')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await _waitFor(tester, () => first.evaluate().isNotEmpty && last.evaluate().isNotEmpty &&
          (tester.getCenter(first).dy < tester.getCenter(last).dy) == (name == '置顶'));
    }
    await move('置底');
    await tester.runAsync(() async {
      expect((await db.rules('txtTocRules')).last['id'], rows.first['id']);
      await expectLater(db.reorderRules(true, rows, 1, 0), throwsFormatException);
    });
    await move('置顶');
    final latest = (await tester.runAsync(() => db.rules('txtTocRules')))!;
    expect(latest.first['id'], rows.first['id']);
  });

  testWidgets('字典规则排序绑定名称，拖动后已勾选规则仍可批量操作', (tester) async {
    final db = await _library(tester);
    await tester.runAsync(() => db.importRules('dictRule', [
      for (final (index, name) in ['甲', '乙', '丙'].indexed)
        {'name': name, 'urlRule': 'https://example.org/$index', 'showRule': 'body', 'sortNumber': index + 10},
    ]));
    await tester.pumpWidget(MaterialApp(theme: ThemeData(useMaterial3: false), home: _rules(db, tab: 2)));
    await _waitFor(tester, () => find.text('甲').evaluate().isNotEmpty);
    await tester.tap(find.text('甲'));
    await tester.pumpAndSettle();
    final list = tester.widget<ReorderableListView>(find.byType(ReorderableListView));
    list.onReorderStart!(0);
    list.onReorderItem!(0, 2);
    await _waitFor(tester, () => find.text('甲').evaluate().isNotEmpty && find.text('丙').evaluate().isNotEmpty &&
        tester.getCenter(find.text('甲')).dy > tester.getCenter(find.text('丙')).dy);
    await tester.pumpAndSettle();
    final latest = (await tester.runAsync(() => db.rules('dictRules')))!;
    expect(latest.map((r) => r['name']), ['乙', '丙', '甲']);
    expect(latest.map((r) => r['order']), [10, 11, 12]);
    final row = find.ancestor(of: find.text('甲'), matching: find.byType(ReorderableDelayedDragStartListener));
    expect(tester.widget<Checkbox>(find.descendant(of: row, matching: find.byType(Checkbox))).value, isTrue);
    expect(find.text('全选（1/3）'), findsOneWidget);
    await tester.tap(find.byTooltip('批量操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('禁用所选'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await _waitFor(tester, () => find.text('全选（1/3）').evaluate().isNotEmpty &&
        !tester.widget<Switch>(find.descendant(of: row, matching: find.byType(Switch))).value);
    final disabled = (await tester.runAsync(() => db.rules('dictRules')))!;
    expect(disabled.where((row) => row['enabled'] != true).map((row) => row['name']), ['甲']);
  });
}
