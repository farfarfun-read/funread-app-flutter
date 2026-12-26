import 'dart:convert';
import 'package:funread_app_flutter/reader_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/edit_book.dart';

void main() {
  testWidgets('cover callbacks keep pending metadata until the toolbar requests save', (tester) async {
    const channel = MethodChannel('funread/editBook');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    final pixel = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'artwork') return {'image': pixel, 'drawName': true, 'drawAuthor': true};
      if (call.method == 'preview') return null;
      if (call.method == 'config') {
        return {
          'primary': 0xff111111, 'save': pixel,
          'labels': {'title': '编辑书籍', 'save': '保存', 'name': '书名', 'author': '作者', 'intro': '简介', 'image': '封面',
            'choose': '本地', 'change': '换源', 'refresh': '刷新', 'type': '类型', 'cover': '链接'},
          'types': ['文本', '音频', '图片', '文件'],
          'accent': 0xff006622, 'text': 0xff333333, 'background': 0xffffffff,
        };
      }
      if (call.method == 'ready') {
        return {'name': '雪', 'author': '林', 'intro': '原简介', 'cover': 'original', 'type': 0};
      }
      calls.add(call);
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
    });
    Future<void> event(String method, [Object? args]) async {
      await messenger.handlePlatformMessage(channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, args)), null);
      if (method == 'coverLoading' && args == true) {
        await tester.pump();
      } else {
        await tester.pumpAndSettle();
      }
    }

    await tester.pumpWidget(const MaterialApp(home: EditBookScreen()));
    await tester.pumpAndSettle();
    for (var i = 0; i < 100 && find.byType(ReaderCover).evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(tester.getSize(find.byType(ReaderCover)), const Size(90, 126));
    final fields = find.byType(TextField);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(fields.first);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    expect(tester.widget<TextField>(fields.first).textInputAction, TextInputAction.next);
    await tester.enterText(fields.first, '雪国');
    await tester.enterText(fields.at(2), 'manual');
    await tester.tap(find.text('刷新'));
    expect(calls.single.arguments, 'manual');
    await tester.tap(find.text('换源'));
    await tester.tap(find.text('本地'));
    await event('coverLoading', true);
    expect(tester.widget<TextField>(fields.at(2)).readOnly, isTrue);
    expect(tester.widget<IconButton>(find.byType(IconButton).last).onPressed, isNull);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await event('coverLoading', false);
    expect(tester.widget<TextField>(fields.at(2)).readOnly, isFalse);
    expect(find.text('manual'), findsOneWidget);
    await event('cover', {'url': 'local', 'preview': 'local'});
    expect(find.text('雪国'), findsOneWidget);
    expect(find.text('local'), findsOneWidget);
    await tester.tap(find.byType(DropdownButton<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('音频').last);
    await tester.pumpAndSettle();
    await tester.enterText(fields.last, '多行\n😀');
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();
    expect(calls.map((c) => c.method), ['refresh', 'change', 'choose', 'save']);
    expect(calls.last.arguments, {'name': '雪国', 'author': '林', 'type': 1, 'intro': '多行\n😀', 'cover': 'local'});
  });
}
