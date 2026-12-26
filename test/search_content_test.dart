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
        if (call.arguments['index'] == 23) {
          return {'title': '章节23', 'text': '雪😀雪<a>', 'start': 3, 'length': 1, 'current': true};
        }
        return {
          'current': true,
          'title': '章节${call.arguments['index']}', 'text': '雪', 'start': 0, 'length': 1,
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: SearchContentScreen()));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    final hit = find.text('章节23\n雪😀雪<a>');
    final spans = tester.widget<Text>(hit).textSpan! as TextSpan;
    final parts = spans.children!.cast<TextSpan>();
    expect(parts[1].text, '\n雪😀');
    expect(parts[2].text, '雪');
    expect(parts[2].style!.color, const Color(0xffcc4444));
    expect(parts[3].text, '<a>');
    await tester.tap(hit);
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
    await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(
      const MethodCall('progress', {'revision': 0, 'size': 4, 'running': true, 'empty': false})), null);
    await tester.pump();
    expect(find.text('无结果'), findsOneWidget);
    expect(find.byIcon(Icons.stop), findsNothing);
  });
}
