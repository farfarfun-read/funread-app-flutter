import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/source_debug.dart';

void main() {
  testWidgets('debug shortcuts and live logs keep links and clear on restart', (tester) async {
    const channel = MethodChannel('funread/sourceDebug');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    const url = 'https://a.example';
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'book': true, 'hint': '关键字', 'actions': {'search': '搜索源码'},
          'labels': {'clear': '清除', 'search': '搜索', 'scan': '扫码', 'more': '更多'},
          'scanIcon': base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='),
          'background': 0xffffffff, 'primary': 0xff666666, 'secondary': 0xff777777,
          'button': 0x44666666, 'press': 0x44888888, 'text': 0xff111111, 'accent': 0xff337733,
        };
      }
      if (call.method == 'ready') {
        return {'logs': [], 'loading': false, 'help': true, 'keyword': '雪', 'choices': [['分类', '分类::/a'], ['科幻', '科幻::/b']]};
      }
      calls.add(call);
      if (call.method == 'pickOption') return 1;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<void> event(String method, Object? data) async {
      await messenger.handlePlatformMessage(channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, data)), null);
      await tester.pump();
    }

    await tester.pumpWidget(const MaterialApp(home: SourceDebugScreen()));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('分类::/a'));
    await tester.pumpAndSettle();
    expect(calls.first.arguments['items'], ['分类', '科幻']);
    expect(calls.last.arguments, '科幻::/b');
    final field = find.byType(TextField);
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.text('雪'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, '雪');
    await tester.enterText(field, url);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('++https'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, '++$url');
    await tester.enterText(field, '--$url');
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('--https://www.zhaishuyuan.com'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, '--$url');
    await tester.tap(find.byTooltip('扫码'));
    expect(calls.last.arguments, 'scan');
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('搜索源码'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'action');
    expect(calls.last.arguments, 'search');
    await event('help', false);
    await event('loading', true);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await event('append', {'text': url, 'links': [[0, url.length, url]]});
    await event('loading', false);
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.tapAt(tester.getTopLeft(find.text(url)) + const Offset(8, 8));
    expect(calls.last.method, 'link');
    expect(calls.last.arguments, url);
    await event('clear', null);
    expect(find.text(url), findsNothing);
  });

  testWidgets('feed debugger shows source menu without a search field', (tester) async {
    const channel = MethodChannel('funread/sourceDebug');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => call.method == 'config' ? {
      'background': 0xffffffff, 'primary': 0xff666666, 'book': false,
      'labels': {'title': '调试', 'more': '更多'}, 'actions': {'list': '列表源码', 'content': '正文源码'},
    } : {'logs': [], 'choices': []});
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: SourceDebugScreen()));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('调试'), findsOneWidget);
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.text('列表源码'), findsOneWidget);
    expect(find.text('正文源码'), findsOneWidget);
  });
}
