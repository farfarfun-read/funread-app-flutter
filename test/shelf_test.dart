import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/shelf.dart';

void main() {
  testWidgets('shelf reads and edits by identity, swipes tabs and enters folders', (tester) async {
    const channel = MethodChannel('funread/shelf');
    const book = {
      'key': 'local', 'name': '雪', 'author': '甲', 'unread': 8,
      'current': 'Chapter 1', 'latest': 'Chapter 9',
    };
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (call) async {
      if (call.method == 'create') return call.arguments['id'];
      if (call.method == 'resize') return call.arguments;
      return null;
    });
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'labels': {'empty': '空书架', 'cover': '封面'},
          'background': 0xffffffff, 'text': 0xff333333, 'secondary': 0xff666666, 'accent': 0xff006622,
          'shelf': {'items': [book], 'group': -1, 'layout': 0, 'count': 2, 'position': 0, 'refresh': true},
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
    });
    await tester.pumpWidget(const MaterialApp(home: ShelfScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Chapter 1'), findsOneWidget);
    expect(find.text('8'), findsOneWidget);
    await tester.tap(find.text('雪'));
    expect(calls.single.method, 'read');
    expect(calls.single.arguments, 'local');
    await tester.longPress(find.text('雪'));
    expect(calls.last.method, 'info');
    await tester.drag(find.byType(ListView), const Offset(-160, 0));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'tab');
    expect(calls.last.arguments, 1);
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('update', {
        'items': [{'folder': 4, 'name': '收藏'}, book], 'group': -100, 'layout': 1, 'count': 1,
      })),
      null,
    );
    await tester.pumpAndSettle();
    expect(find.byType(GridView), findsOneWidget);
    expect(find.text('Chapter 1'), findsNothing);
    await tester.tap(find.text('收藏'));
    expect(calls.last.method, 'folder');
    expect(calls.last.arguments, 4);
    await tester.longPress(find.text('收藏'));
    expect(calls.last.method, 'editFolder');
    await tester.pumpWidget(const SizedBox());
  });
}
