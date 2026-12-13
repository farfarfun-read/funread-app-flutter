import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/explore_books.dart';

void main() {
  testWidgets('discovery appends until full, refreshes shelf, supports retry and details', (tester) async {
    const channel = MethodChannel('funread/exploreBooks');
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
          'title': '分类', 'failure': '点击查看详情',
          'background': 0xffffffff, 'text': 0xff333333, 'primary': 0xff234567,
          'secondary': 0xff666666, 'accent': 0xff006622,
          'labels': {'error': '错误', 'retry': '重试', 'empty': '空', 'end': '到底了'},
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
    });
    Future<void> event(String method, Object data) async {
      await messenger.handlePlatformMessage(channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, data)), null);
      await tester.pump();
    }

    await tester.pumpWidget(const MaterialApp(home: ExploreBooksScreen()));
    await tester.pump();
    expect(calls.single.method, 'ready');
    await event('books', []);
    await tester.tap(find.text('空'));
    await tester.pump();
    const page = [
      {'key': 'book', 'name': '雪国', 'author': '甲', 'by': '作者 甲',
       'kinds': ['文学'], 'intro': '简介', 'latest': '终章', 'inShelf': false}
    ];
    await event('books', page);
    expect(calls.where((c) => c.method == 'more'), hasLength(2));
    await event('shelf', ['book']);
    expect(find.byIcon(Icons.bookmark), findsOneWidget);
    expect(find.text('null'), findsNothing);
    await tester.tap(find.text('雪国'));
    expect(calls.last.arguments, 'book');
    await event('error', '离线');
    await tester.tap(find.text('点击查看详情'));
    await tester.pumpAndSettle();
    expect(find.text('离线'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pump();
    expect(calls.where((c) => c.method == 'more'), hasLength(3));
    await event('books', page);
    await tester.pumpAndSettle();
    expect(find.text('到底了'), findsOneWidget);
  });
}
