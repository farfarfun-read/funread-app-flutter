import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/sources.dart';

import 'store.dart';

void main() {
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
