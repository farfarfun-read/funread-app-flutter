import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/explore.dart' show ExploreFooter;
import 'package:funread_app_flutter/explore_books.dart';

import 'cover_fixture.dart';

void main() {
  testWidgets('discovery appends until full, refreshes shelf, supports retry and details', (tester) async {
    const channel = MethodChannel('funread/exploreBooks');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'artwork') return coverFixture();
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
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    int getRequest() => calls.lastWhere((c) => c.method == 'ready' || c.method == 'more').arguments;
    Future<void> event(String method, Object data, {int? request}) async {
      final key = {'books': 'items', 'shelf': 'keys', 'error': 'message'}[method]!;
      await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(
        MethodCall(method, {'request': request ?? getRequest(), key: data})), null);
      await tester.pump();
    }

    await tester.pumpWidget(const MaterialApp(home: ExploreBooksScreen()));
    await tester.pump();
    expect(calls.single.method, 'ready');
    expect(tester.getSize(find.byType(ExploreFooter)).height, 48);
    await event('books', []);
    await tester.tap(find.text('空'));
    await tester.pump();
    const page = [
      {'key': 'book', 'name': '雪国', 'author': '甲', 'by': '作者 甲',
       'kinds': ['文学'], 'intro': '简介', 'latest': '终章', 'inShelf': false}
    ];
    final second = getRequest();
    await event('books', page);
    expect(calls.where((c) => c.method == 'more'), hasLength(2));
    expect(getRequest(), greaterThan(second));
    await event('books', [], request: second);
    await event('error', '过期', request: second);
    expect(find.text('雪国'), findsOneWidget);
    expect(find.text('点击查看详情'), findsNothing);
    await event('shelf', ['book']);
    await event('shelf', [], request: second);
    expect(find.byIcon(Icons.circle), findsOneWidget);
    expect(find.text('null'), findsNothing);
    await tester.tap(find.text('雪国'));
    expect(calls.last.arguments, 'book');
    final failed = getRequest();
    await event('error', '离线');
    await event('books', []);
    expect(tester.getSize(find.byType(ExploreFooter)).height, 48);
    await tester.tap(find.text('点击查看详情'));
    await tester.pumpAndSettle();
    expect(find.text('离线'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pump();
    expect(calls.where((c) => c.method == 'more'), hasLength(3));
    await event('error', '过期', request: failed);
    await event('books', page);
    await event('error', '迟到的错误');
    await tester.pumpAndSettle();
    expect(find.text('到底了'), findsOneWidget);
  });
}
