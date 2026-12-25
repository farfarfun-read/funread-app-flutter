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
          return {'books': [], 'history': ['雪山', '旧词']};
        case 'hasLocal':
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
    await tester.tap(find.text('雪山'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'query');
    expect(calls.where((c) => c.method == 'submit'), isEmpty);
    await messenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(const MethodCall('suggest', {
        'books': [{'name': '本地雪山', 'key': 'local'}], 'history': ['雪山'],
      })), null);
    await tester.pumpAndSettle();
    await tester.tap(find.text('本地雪山'));
    expect(calls.last.method, 'local');
    expect(calls.last.arguments, 'local');
    await tester.tap(find.descendant(of: find.byType(Wrap), matching: find.text('雪山')));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'submit');
    expect(calls.last.arguments, '雪山');
    await messenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(const MethodCall('status', {'loading': true, 'more': true})), null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byIcon(Icons.stop));
    expect(calls.last.method, 'stop');
  });
}
