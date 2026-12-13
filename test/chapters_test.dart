import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/chapters.dart';

void main() {
  testWidgets('chapter pages keep the selection, cache markers and filtered indices', (tester) async {
    const channel = MethodChannel('funread/chapters');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'config':
          return {
            'background': 0xffffffff, 'bar': 0xffffffff, 'volume': 0xffcccccc, 'accent': 0xff006622,
            'text': 0xff333333, 'secondary': 0xff666666,
            'labels': {'top': '顶部', 'bottom': '底部', 'success': '成功', 'retry': '重试'},
          };
        case 'ready':
          return {
            'current': 1, 'start': 0, 'generation': 1, 'label': '第一章(2/99)',
            'meta': [0, 2, 1, ...List.filled(96, 0)], 'words': true,
          };
        case 'page':
          if (call.arguments['generation'] == 2) return [[98, '末章', null, null, false, false, true]];
          final start = call.arguments['position'] as int;
          return [
            for (var i = start; i < start + 48 && i < 99; i++)
              [i, '章节 $i', i == 2 ? '昨天' : null, i == 1 ? '123字' : null, i == 0, i == 2, i != 2],
          ];
        default:
          calls.add(call);
          return null;
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<void> send(String name, Object value) async {
      await messenger.handlePlatformMessage(channel.name,
          channel.codec.encodeMethodCall(MethodCall(name, value)), null);
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(const MaterialApp(home: ChapterListScreen()));
    await tester.pumpAndSettle();
    expect(find.text('123字'), findsOneWidget);
    expect(find.text('昨天'), findsOneWidget);
    expect(find.byIcon(Icons.cloud_outlined), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    expect(find.byIcon(Icons.check), findsOneWidget);
    await send('cached', 2);
    expect(find.byIcon(Icons.cloud_outlined), findsNothing);
    await send('words', false);
    expect(find.text('123字'), findsNothing);
    await tester.tap(find.byTooltip('底部'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('章节 98'));
    expect(calls.last.method, 'title');
    expect(calls.last.arguments['position'], 98);
    await send('list', {
      'current': 1, 'start': 0, 'generation': 2, 'label': '第一章(2/99)', 'meta': [0], 'words': false,
    });
    await tester.tap(find.text('末章'));
    expect(calls.last.method, 'open');
    expect(calls.last.arguments, {'generation': 2, 'position': 0});
  });
}
