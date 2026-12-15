import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/reader_menu.dart';

import 'reader_panel.dart';

void main() {
  testWidgets('reader menu follows chapter edges, seeks on release and separates long press', (tester) async {
    const channel = MethodChannel('funread/readerMenu');
    final messenger = tester.binding.defaultBinaryMessenger;
    final icon = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    const actions = ['catalog', 'aloud', 'style', 'settings'];
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'background': 0xff222222, 'text': 0xffffffff, 'accent': 0xff00aaff,
          'max': 12, 'position': 0, 'previous': false, 'next': true,
          'labels': {'previous': '上一章', 'next': '下一章',
            'catalog': '目录', 'aloud': '朗读', 'style': '界面', 'settings': '设置'},
          'icons': {for (final action in actions) action: icon}};
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Center(child: SizedBox(
      width: 320, height: 120, child: ReaderMenuPanel()))));
    await waitForPanel(tester, 4);
    expect(calls.single.method, 'height');
    expect(calls.single.arguments, greaterThanOrEqualTo(104));
    calls.clear();
    await tester.tap(find.text('上一章'));
    await tester.tap(find.text('下一章'));
    final slider = find.byType(Slider);
    final touch = await tester.startGesture(tester.getCenter(slider));
    await tester.pump();
    expect(calls.map((call) => call.method), ['next', 'seekStart']);
    await touch.up();
    await tester.pumpAndSettle();
    expect(calls.last.method, 'seek');
    expect(calls.last.arguments, 6);
    await messenger.handlePlatformMessage(channel.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('state',
        {'previous': true, 'next': false, 'max': 2, 'position': 1})), (_) {});
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(slider).value, 1);
    calls.clear();
    for (final label in ['上一章', '下一章', '目录', '朗读', '界面', '设置']) {
      await tester.tap(find.text(label));
    }
    await tester.longPress(find.text('朗读'));
    await tester.pumpAndSettle();
    expect(calls.map((call) => call.method), ['previous', ...actions, 'aloudSettings']);
  });
}
