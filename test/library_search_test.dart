import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_sources.dart';

class _Books extends Fake implements Library {
  final saved = <String>[];
  final pendingSources = Completer<List<Map>>();
  bool cleared = false;

  @override
  Future<List<Map>> search(String text) async => text == '雪' ? [{'name': '雪山', 'bookUrl': 'local'}] : [];

  @override
  Future<List<Map>> history({bool recent = false, String query = ''}) async =>
      !cleared && '旧词'.contains(query) ? [{'word': '旧词'}] : [];

  @override
  Future<void> clearHistory() async => cleared = true;

  @override
  Future<void> saveQuery(String term) async => saved.add(term);

  @override
  Future<List<Map>> allSources(bool rss) => pendingSources.future;
}

void main() {
  testWidgets('输入中文书名后点搜索按钮就提交，等待书源时显示进度，无可用书源明确提示', (tester) async {
    final db = _Books();
    await tester.pumpWidget(MaterialApp(home: OnlineSearch(
      library: db, read: (_) async {}, colors: const {
        'primary': 0xff1255aa, 'background': 0xffffffff, 'text': 0xff222222, 'secondary': 0xff555555,
      },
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
      library: db, read: (url) async => opened = url, colors: const {
        'primary': 0xff1255aa, 'background': 0xffffffff, 'text': 0xff222222, 'secondary': 0xff555555,
      },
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
