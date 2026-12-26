import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/search.dart';

import 'cover_fixture.dart';

void main() {
  testWidgets('history shows local matches before searching and respects manual stop', (tester) async {
    const channel = MethodChannel('funread/search');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    final delayed = Completer<bool>();
    Future<void> reply(String method, int request, Map data) async {
      await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(
        MethodCall(method, {'request': request, ...data})), null);
      await tester.pump();
    }
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'artwork') return coverFixture();
      switch (call.method) {
        case 'config':
          return {
            'key': '', 'precision': false,
            'background': 0xffffffff, 'primary': 0xff008844, 'accent': 0xff006622,
            'text': 0xff333333, 'secondary': 0xff666666,
            'labels': {
              'hint': '关键词', 'shelf': '书架', 'history': '历史', 'clear': '清空',
              'search': '搜索', 'prompt': '提示', 'confirm': '确认清空？', 'yes': '是', 'no': '否',
            },
          };
        case 'ready':
          return {'request': 0, 'books': [], 'history': ['雪山', '旧词']};
        case 'hasLocal':
          if (call.arguments == '旧词') return delayed.future;
          return call.arguments == '雪山';
        default:
          calls.add(call);
          return null;
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: SearchScreen()));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('历史')).dx, 6);
    expect(tester.getTopLeft(find.text('雪山')).dx, 15);
    expect(tester.widget<TextField>(find.byType(TextField)).style!.fontSize, 14);
    expect(tester.testTextInput.isVisible, isTrue);
    expect(calls.where((call) => call.method == 'keyboard'), hasLength(1));
    expect(find.byTooltip('搜索'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byTooltip('搜索'), findsNothing);
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(find.byTooltip('搜索'), findsOneWidget);
    await tester.longPress(find.text('旧词'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'delete');
    await tester.tap(find.text('旧词'));
    await tester.tap(find.text('雪山'));
    await tester.pumpAndSettle();
    delayed.complete(false);
    await tester.pump();
    expect(calls.last.method, 'query');
    expect(calls.last.arguments, {'key': '雪山', 'request': 1});
    expect(calls.where((c) => c.method == 'submit'), isEmpty);
    await tester.enterText(find.byType(TextField), '雪');
    await tester.enterText(find.byType(TextField), '雪山');
    expect(calls.last.arguments, {'key': '雪山', 'request': 3});
    await reply('suggest', 3, {
      'books': [{'name': '本地雪山', 'key': 'local'}], 'history': ['雪山'],
    });
    await reply('suggest', 1, {'books': [], 'history': ['过期']});
    await tester.pumpAndSettle();
    expect(find.text('过期'), findsNothing);
    await tester.tap(find.text('本地雪山'));
    expect(calls.last.method, 'local');
    expect(calls.last.arguments, 'local');
    await tester.tap(find.descendant(of: find.byType(Wrap), matching: find.text('雪山')));
    await tester.pump();
    expect(calls.last.method, 'submit');
    expect(calls.last.arguments, {'key': '雪山', 'request': 4});
    await reply('status', 4, {'loading': true, 'more': false});
    await reply('status', 1, {'loading': false, 'more': true});
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byIcon(Icons.stop));
    expect(calls.last.method, 'stop');
    expect(calls.last.arguments, {'key': '雪山', 'request': 5});
    await reply('status', 4, {'loading': true, 'more': true});
    await reply('results', 4, {'items': [{'key': 'stale'}]});
    await reply('empty', 4, {'precision': false, 'scope': '旧范围'});
    await tester.pumpAndSettle();
    expect(find.byType(SearchResultTile), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(FloatingActionButton), findsNothing);
    await messenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(const MethodCall('intent', '')), null);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    expect(calls.where((call) => call.method == 'query').last.arguments, {'key': '', 'request': 6});
  });
}
