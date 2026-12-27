import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/keyboard_assists.dart';

import 'store.dart';

void main() {
  testWidgets('keyboard edits, cancellation and reordering use the confirmed list', (tester) async {
    const channel = MethodChannel('funread/keyboardAssists');
    final calls = <MethodCall>[];
    final store = testStore('keyboardAssists', [[0, '甲', 'text', 1], [0, '乙', '', 2]]);
    Future<void> settle() async {
      await tester.pump();
      bool ready() => find.byWidgetPredicate((w) =>
          w is IconButton && w.tooltip == '添加' && w.onPressed != null).evaluate().isNotEmpty;
      for (var i = 0; i < 100 && !ready(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      expect(ready(), isTrue);
      await tester.pumpAndSettle();
    }
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'primary': 0xff006622, 'text': 0xff222222, 'divider': 0xffeeeeee,
          'labels': {'add': '添加', 'title': '辅助按键', 'edit': '编辑', 'ok': '确定',
            'cancel': '取消', 'delete': '删除', 'retry': '重试'},
        };
      }
      if (call.method == 'open' || call.method == 'close') return null;
      calls.add(call);
      return {'store': store, 'revision': calls.length};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: KeyboardAssists()));
    await settle();
    await tester.tap(find.text('甲'));
    await tester.pumpAndSettle();
    expect(find.text('text'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(calls.single.method, 'load');
    await tester.tap(find.byTooltip('添加'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '丙');
    await tester.enterText(find.byType(TextFormField).last, '😀');
    await tester.tap(find.text('确定'));
    await settle();
    expect(calls.last.method, 'save');
    expect(calls.last.arguments, {'revision': 1, 'key': '丙', 'value': '😀'});
    await tester.tap(find.byTooltip('删除').last);
    await settle();
    expect(calls.last.method, 'delete');
    expect(calls.last.arguments, {'revision': 2, 'index': 1});
    expect(find.text('乙'), findsOneWidget);
    tester.widget<ReorderableListView>(find.byType(ReorderableListView)).onReorderItem!(0, 1);
    await settle();
    expect(calls.last.method, 'move');
    expect(calls.last.arguments, {'revision': 3, 'index': 0, 'target': 1});
  });
}
