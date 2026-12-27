import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/sources.dart';

import 'store.dart';

void main() {
  testWidgets('batch picker filters enabled sources even when accessibility skips onChanged', (tester) async {
    const channel = MethodChannel('funread/sourcePicker');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'primary': 0xff000000, 'accent': 0xff444444, 'text': 0xff111111,
          'labels': {'clear': 'Clear', 'overflow': 'More', 'delay': 'Delay'}, 'hint': 'Source',
        };
      }
      if (call.method != 'ready') calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final store = testStore('book_sources', [
      for (final (i, key) in ['a','b','c'].indexed)
        [key, 'CI-${i + 1}', '雪', 0, null, i, i != 1, true, ...List.filled(10, null),
          42, 0, 0, ...List.filled(9, null)],
    ]);
    await tester.pumpWidget(const MaterialApp(home: SourcesScreen.picker()));
    await tester.pumpAndSettle();
    await messenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(MethodCall('update', {'store': store, 'revision': 5})), null);
    await waitForRows(tester, 'CI-1 (雪)', 1);
    expect(find.text('CI-2 (雪)'), findsNothing);
    expect(find.byType(Checkbox), findsNothing);
    expect(find.byType(BackButton), findsNothing);
    await tester.enterText(find.byType(TextField), '雪');
    tester.widget<TextField>(find.byType(TextField)).controller!.text = 'CI-3';
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await waitForRows(tester, 'CI-1 (雪)', 0);
    expect(find.text('CI-3 (雪)'), findsOneWidget);
    Future<void> setFilter(String text) async {
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      final editor = find.semantics.byAction(ui.SemanticsAction.setText).evaluate().single;
      editor.owner!.performAction(editor.id, ui.SemanticsAction.setText, text);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.search);
    }
    await setFilter('CI-');
    await waitForRows(tester, 'CI-1 (雪)', 1);
    expect(find.bySemanticsLabel('CI-3 (雪)'), findsOneWidget);
    await setFilter('CI-3');
    await waitForRows(tester, 'CI-1 (雪)', 0);
    expect(find.bySemanticsLabel('CI-1 (雪)'), findsNothing);
    expect(find.bySemanticsLabel('CI-3 (雪)'), findsOneWidget);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delay'));
    await tester.pumpAndSettle();
    expect(calls.removeLast().method, 'delay');
    await tester.tap(find.text('CI-3 (雪)'));
    expect(calls.single.method, 'choose');
    expect(calls.single.arguments, {'key': 'c', 'revision': 5});
  });

  testWidgets('RSS subscriptions use the source key, preserve group queries and confirm deletion', (tester) async {
    const channel = MethodChannel('funread/rss');
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'primary': 0xff228822, 'secondary': 0xff444444,
          'labels': {
            'title': '订阅', 'group': '分组', 'rules': '规则订阅', 'favorites': '收藏',
            'settings': '设置', 'top': '置顶', 'edit': '编辑', 'disable': '禁用',
            'delete': '删除', 'prompt': '提醒', 'confirm': '是否删除', 'yes': '是', 'no': '否',
          },
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: SourcesScreen(explore: false)));
    await tester.pumpAndSettle();
    final store = testStore('rssSources', [
      rssRow('source1','报刊','News',1), rssRow('source2','报刊','Books',2),
    ]);
    Future<void> send(int revision) => messenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(MethodCall('update', {'store': store, 'revision': revision})), null);
    await send(4);
    await waitForRows(tester,'报刊',2);
    await tester.tap(find.text('规则订阅'));
    expect(calls.last.method, 'rules');
    await tester.tap(find.text('报刊').last);
    expect(calls.last.method, 'open');
    expect(calls.last.arguments, {'key': 'source2', 'revision': 4});
    await tester.enterText(find.byType(TextField), 'Book');
    await waitForRows(tester,'报刊',1);
    await tester.tap(find.text('报刊'));
    expect(calls.last.arguments, {'key': 'source2', 'revision': 4});
    await tester.tap(find.byIcon(Icons.groups));
    await tester.pumpAndSettle();
    await tester.tap(find.text('News'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'group:News');
    await tester.tap(find.byIcon(Icons.close));
    await waitForRows(tester,'报刊',2);
    await tester.enterText(find.byType(TextField), 'group:News');
    await waitForRows(tester,'报刊',1);
    await send(3);
    for (final confirm in ['否', '是']) {
      await tester.longPress(find.text('报刊').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(confirm));
      await tester.pumpAndSettle();
      expect(calls.last.method, confirm == '是' ? 'delete' : 'open');
    }
    expect(calls.last.arguments, {'key': 'source1', 'revision': 4});
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    await waitForRows(tester,'报刊',2);
    await tester.longPress(find.text('报刊').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    await send(5);
    await tester.tap(find.text('是'));
    await tester.pumpAndSettle();
    expect(calls.where((c) => c.method == 'delete'), hasLength(1));
  });
}
