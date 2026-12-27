import 'package:funread_app_flutter/reader_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/shelf.dart';

import 'store.dart';
import 'cover_fixture.dart';

void main() {
  testWidgets('shelf reads and edits by identity, swipes tabs and enters folders', (tester) async {
    const channel = MethodChannel('funread/shelf');
    final handle = testStore('books', [[
      'local', '', 'loc_book', '', '雪', '甲', null, null, null, null, null, null,
      null, 256, 0, 'Chapter 9', 0, 0, 0, 9, 'Chapter 1', 0, 0, 0, null, true, 0, 0, null, null, 0,
    ]]);
    const shelf = {
      'loading': [], 'sort': 0, 'showTime': false, 'showUnread': true,
    };
    Future<void> settle(Finder visible) async {
      await tester.pump();
      for (var i = 0; i < 100 && visible.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'store') return handle;
      if (call.method == 'artwork') return coverFixture();
      if (call.method == 'config') {
        return {
          'labels': {'empty': '空书架', 'cover': '封面', 'title': '书架', 'search': '搜索', 'more': '更多'},
          'primary': 0xff006622, 'icon': coverFixture()['image'], 'search': 10, 'actions': {20: '布局'},
          'background': 0xffffffff, 'text': 0xff333333, 'secondary': 0xff666666, 'accent': 0xff006622,
          'shelf': {...shelf, 'folders': false, 'folderRows': [], 'tabs': [{'id': -1, 'name': '全部'}, {'id': 1 << 35, 'name': '分组'}], 'group': -1, 'layout': 0, 'count': 2, 'position': 0, 'refresh': true},
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: ShelfScreen()));
    await settle(find.text('Chapter 1'));
    expect(find.text('Chapter 1'), findsOneWidget);
    expect(find.text('8'), findsOneWidget);
    expect(tester.widget<ReaderCover>(find.byType(ReaderCover)).name, '雪');
    expect(find.byType(AndroidView), findsNothing);
    await tester.tap(find.text('雪'));
    expect(calls.single.method, 'read');
    expect(calls.single.arguments, {'group': -1, 'key': 'local'});
    await tester.longPress(find.text('雪'));
    expect(calls.last.method, 'info');
    await tester.drag(find.byType(ListView), const Offset(-160, 0));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'tab');
    expect(calls.last.arguments, {'id': 1 << 35, 'count': 1});
    await tester.longPress(find.text('分组'));
    expect(calls.last.method, 'editFolder');
    expect(calls.last.arguments, 1 << 35);
    await tester.tap(find.text('全部'));
    expect(calls.last.method, 'tab');
    expect(calls.last.arguments, {'id': -1, 'count': 1});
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
        ...shelf, 'folders': true, 'tabs': [], 'folderTitle': '', 'folderRows': [{'folder': 4, 'name': '收藏'}], 'group': -100, 'layout': 1, 'count': 1,
      })),
      null,
    );
    await settle(find.text('收藏'));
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
        ...shelf, 'folders': true, 'folderRows': [], 'tabs': [], 'folderTitle': '收藏', 'group': 4, 'layout': 1,
      })), null);
    await settle(find.text('书架(收藏)'));
    expect(find.text('书架(收藏)'), findsOneWidget);
    expect(find.text('空书架'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
