import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/reader_menu.dart';

import 'reader_panel.dart';

void main() {
  testWidgets('comic menu changes image during drag and keeps both chapter buttons', (tester) async {
    const channel = MethodChannel('funread/readerMenu');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'manga': true, 'background': 0xffffffff, 'primary': 0xff222222,
          'divider': 0xff888888, 'title': 'Offline comic', 'content': 'Content',
          'revision': 1, 'closing': false, 'animate': false,
          'actions': [
            {'id': 100, 'title': 'Gray', 'checked': true},
            {'id': 200, 'title': 'Speed'},
          ], 'icons': <String, Object>{}, 'text': 0xff222222, 'accent': 0xff00aaff,
          'max': 3, 'position': 1, 'previous': true, 'next': true, 'labels': {'previous': 'Prior', 'next': 'Next'}};
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Center(child: SizedBox(
      width: 320, height: 640, child: ReaderMenuPanel()))));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    expect(tester.getSize(find.byType(SingleChildScrollView)).height, 59);
    await tester.tap(find.text('Offline comic'));
    await tester.tap(find.byType(PopupMenuButton<int>));
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
    await tester.tap(find.text('Gray'));
    await tester.pumpAndSettle();
    expect(calls.map((call) => call.method), ['info', 'opened', 'closed', 'action']);
    expect(calls.last.arguments, 100);
    expect(find.byType(ImageIcon), findsNothing);
    calls.clear();
    await tester.tap(find.text('Prior'));
    await tester.tap(find.text('Next'));
    final slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChangeStart!(1);
    slider.onChanged!(1.2);
    slider.onChanged!(1.7);
    slider.onChanged!(2.2);
    await tester.pump();
    expect(calls.map((call) => call.method), ['previous', 'next', 'seekStart', 'seekTo']);
    expect(calls.last.arguments, 2);
    slider.onChangeEnd!(2.2);
    await tester.pumpAndSettle();
    expect(calls.last.method, 'seek');
    expect(tester.widget<Slider>(find.byType(Slider)).value, 2);
    await tester.tapAt(const Offset(400, 300));
    await tester.pump();
    expect(calls.last.method, 'dismiss');
    await messenger.handlePlatformMessage(channel.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('state',
        {'revision': 2, 'animate': true, 'closing': true})), (_) {});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(calls.last.method, 'dismiss');
    await tester.pumpAndSettle();
    expect(calls.last.method, 'hidden');
    expect(calls.last.arguments, 2);
  });

  testWidgets('reader menu follows chapter edges, seeks on release and separates long press', (tester) async {
    const channel = MethodChannel('funread/readerMenu');
    final messenger = tester.binding.defaultBinaryMessenger;
    final icon = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    const actions = ['catalog', 'aloud', 'style', 'settings'];
    const floating = ['search', 'auto', 'replace', 'night'];
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'background': 0xff222222, 'text': 0xffffffff, 'accent': 0xff00aaff,
          'floating': 0xff222222, 'pressed': 0xff111111, 'auto': false, 'night': false,
          'max': 12, 'position': 0, 'previous': false, 'next': true,
          'labels': {for (final key in [...floating, 'stop']) key: key, 'previous': '上一章', 'next': '下一章',
            'catalog': '目录', 'aloud': '朗读', 'style': '界面', 'settings': '设置'},
          'icons': {for (final action in [...actions, ...floating, 'stop', 'day']) action: icon}};
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Center(child: SizedBox(
      width: 320, height: 220, child: ReaderMenuPanel()))));
    await waitForPanel(tester, 8);
    expect(calls.single.method, 'height');
    expect(calls.single.arguments, greaterThanOrEqualTo(175));
    calls.clear();
    for (final key in floating) {
      await tester.tap(find.byTooltip(key));
    }
    await tester.tapAt(tester.getCenter(find.byTooltip('search')) + const Offset(36, 0));
    await tester.pump();
    expect(calls.map((call) => call.method), [...floating, 'dismiss']);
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
        {'previous': true, 'next': false, 'max': 2, 'position': 1, 'auto': true, 'night': true})), (_) {});
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(slider).value, 1);
    expect(find.byTooltip('stop'), findsOneWidget);
    calls.clear();
    for (final label in ['上一章', '下一章', '目录', '朗读', '界面', '设置']) {
      await tester.tap(find.text(label));
    }
    await tester.longPress(find.text('朗读'));
    await tester.pumpAndSettle();
    expect(calls.map((call) => call.method), ['previous', ...actions, 'aloudSettings']);
  });
}
