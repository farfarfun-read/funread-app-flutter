import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/search_content.dart';

void main() {
  testWidgets('chapter search retains reader index, stops, jumps and opens hits', (tester) async {
    const channel = MethodChannel('funread/searchContent');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'primary': 0xff228822, 'bar': 0xffffffff, 'background': 0xffffffff,
          'text': 0xff222222, 'accent': 0xffcc4444,
          'labels': {
            'count': '结果', 'empty': '无结果', 'retry': '重试', 'top': '顶部',
            'bottom': '底部', 'replace': '净化', 'search': '搜索',
          },
        };
      }
      if (call.method == 'ready') {
        return {'fresh': false, 'query': '雪', 'replace': true, 'position': 23, 'revision': 0, 'size': 60};
      }
      if (call.method == 'row') {
        return {
          'current': true,
          'runs': [['章节${call.arguments['index']}\n', null, false], ['雪', 0xffcc4444, true]],
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: SearchContentScreen()));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    await tester.tap(find.text('章节23\n雪'));
    expect(calls.last.arguments['index'], 23);
    await tester.tap(find.byTooltip('底部'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('章节59\n雪'));
    expect(calls.last.arguments['index'], 59);
    await tester.enterText(find.byType(TextField), '新词');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(calls.last.method, 'search');
    expect(calls.last.arguments, '新词');
    await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(
      const MethodCall('progress', {'revision': 1, 'size': 0, 'running': true, 'empty': false})), null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byIcon(Icons.stop));
    expect(calls.last.method, 'stop');
    await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(
      const MethodCall('progress', {'revision': 1, 'size': 0, 'running': false, 'empty': true})), null);
    await tester.pumpAndSettle();
    expect(find.text('无结果'), findsOneWidget);
  });
}
