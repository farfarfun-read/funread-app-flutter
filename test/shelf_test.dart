import 'package:funread_app_flutter/reader_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/shelf.dart';

import 'cover_fixture.dart';

void main() {
  testWidgets('shelf reads and edits by identity, swipes tabs and enters folders', (tester) async {
    const channel = MethodChannel('funread/shelf');
    const book = {
      'key': 'local', 'name': '雪', 'author': '甲', 'unread': 8,
      'current': 'Chapter 1', 'latest': 'Chapter 9',
    };
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'artwork') return coverFixture();
      if (call.method == 'config') {
        return {
          'labels': {'empty': '空书架', 'cover': '封面', 'title': '书架', 'search': '搜索', 'more': '更多'},
          'primary': 0xff006622, 'icon': coverFixture()['image'], 'search': 10, 'actions': {20: '布局'},
          'background': 0xffffffff, 'text': 0xff333333, 'secondary': 0xff666666, 'accent': 0xff006622,
          'shelf': {'tabs': [{'id': -1, 'name': '全部'}, {'id': 1 << 35, 'name': '分组'}], 'items': [book], 'group': -1, 'layout': 0, 'count': 2, 'position': 0, 'refresh': true},
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: ShelfScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Chapter 1'), findsOneWidget);
    expect(find.text('8'), findsOneWidget);
    expect(tester.widget<ReaderCover>(find.byType(ReaderCover)).name, '雪');
    expect(find.byType(AndroidView), findsNothing);
    await tester.tap(find.text('雪'));
    expect(calls.single.method, 'read');
    expect(calls.single.arguments, 'local');
    await tester.longPress(find.text('雪'));
    expect(calls.last.method, 'info');
    await tester.drag(find.byType(ListView), const Offset(-160, 0));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'tab');
    expect(calls.last.arguments, 1 << 35);
    await tester.longPress(find.text('分组'));
    expect(calls.last.method, 'editFolder');
    expect(calls.last.arguments, 1 << 35);
    await tester.tap(find.text('全部'));
    expect(calls.last.method, 'tab');
    expect(calls.last.arguments, -1);
    await tester.tap(find.byTooltip('搜索'));
    expect(calls.last.method, 'item');
    expect(calls.last.arguments, 10);
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('布局'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'item');
    expect(calls.last.arguments, 20);
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('update', {
        'tabs': [], 'folderTitle': '', 'items': [{'folder': 4, 'name': '收藏'}, book], 'group': -100, 'layout': 1, 'count': 1,
      })),
      null,
    );
    await tester.pumpAndSettle();
    expect(find.text('书架'), findsOneWidget);
    expect(find.byType(GridView), findsOneWidget);
    expect(find.text('Chapter 1'), findsNothing);
    expect(tester.widget<ReaderCover>(find.byType(ReaderCover).first).name, '');
    await messenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(MethodCall('artwork', coverFixture(defaultOnly: true))), null);
    await tester.pump();
    expect(tester.widget<ReaderCover>(find.byType(ReaderCover).last).settings['defaultOnly'], isTrue);
    await tester.tap(find.text('收藏'));
    expect(calls.last.method, 'folder');
    expect(calls.last.arguments, 4);
    await tester.longPress(find.text('收藏'));
    expect(calls.last.method, 'editFolder');
    await messenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(const MethodCall('update', {
        'tabs': [], 'folderTitle': '收藏', 'items': [], 'group': 4, 'layout': 1,
      })), null);
    await tester.pumpAndSettle();
    expect(find.text('书架(收藏)'), findsOneWidget);
    expect(find.text('空书架'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
