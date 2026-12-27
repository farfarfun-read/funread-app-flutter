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
          'actions': ['gray_manga', 'manga_auto_page_speed'], 'checks': {'gray_manga': true},
          'titles': {'manga_auto_page_speed': 'Speed 7'}, 'icons': <String, Object>{}, 'text': 0xff222222, 'accent': 0xff00aaff,
          'max': 3, 'position': 1, 'previous': true, 'next': true, 'labels': {'gray_manga': 'Gray', 'previous': 'Prior', 'next': 'Next'}};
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
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    expect(find.text('Speed 7'), findsOneWidget);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
    await tester.tap(find.text('Gray'));
    await tester.pumpAndSettle();
    expect(calls.map((call) => call.method), ['info', 'opened', 'closed', 'action']);
    expect(calls.last.arguments, 'gray_manga');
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
    expect(calls.map((call) => call.method), ['previous', 'next', 'seekTo']);
    expect(calls.last.arguments, 2);
    slider.onChangeEnd!(2.2);
    await tester.pumpAndSettle();
    expect(calls.last.method, 'seekTo');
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
    const prompt = {'background': 0xffffffff, 'text': 0xff222222, 'accent': 0xff00aaff,
      'labels': {'title': 'Confirm', 'cancel': 'No', 'ok': 'Yes'}};
    const actions = ['catalog', 'aloud', 'style', 'settings'];
    const floating = ['search', 'auto', 'replace', 'night'];
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'background': 0xff222222, 'text': 0xffffffff, 'accent': 0xff00aaff,
          'primary': 0xff222222, 'divider': 0xff888888, 'revision': 7, 'animate': true,
          'closing': false, 'title': 'Book', 'content': 'Content', 'more': 'More',
          'browserPrompt': {...prompt, 'message': 'Open in browser?'},
          'chapterPrompt': {...prompt, 'message': 'Jump to chapter?'},
          'addition': true, 'chapter': 'First', 'url': 'https://example.com', 'source': 'Source',
          'actions': ['refresh', 'refresh_all', 'login', 'enable_replace'],
          'checks': {'enable_replace': false}, 'seekContext': [7, 'book', 0, 'a', 'page', 3],
          'brightnessVisible': true, 'brightness': 100, 'automatic': true, 'disabled': 0xff888888,
          'floating': 0xff222222, 'pressed': 0xff111111, 'auto': false, 'night': false,
          'max': 12, 'position': 0, 'previous': false, 'next': true,
          'labels': {'refresh': 'Refresh', 'refresh_all': 'Refresh all', 'login': 'Login',
            'enable_replace': 'Replace text', for (final key in [...floating, 'stop', 'automatic', 'side']) key: key, 'previous': '上一章', 'next': '下一章',
            'catalog': '目录', 'aloud': '朗读', 'style': '界面', 'settings': '设置'},
          'icons': {for (final action in [...actions, ...floating, 'stop', 'day', 'automatic', 'side', 'refresh']) action: icon}};
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Center(child: SizedBox(
      width: 320, height: 580, child: ReaderMenuPanel()))));
    await waitForPanel(tester, 11);
    await tester.pumpAndSettle();
    expect(calls.single.method, 'shown');
    expect(calls.single.arguments, 7);
    expect(tester.getTopLeft(find.text('Book')).dx - tester.getTopLeft(find.byType(ReaderMenuPanel)).dx, 72);
    expect(tester.getTopLeft(find.text('https://example.com')).dy -
      tester.getTopLeft(find.text('First')).dy, closeTo(19, 1));
    calls.clear();
    await tester.tap(find.text('https://example.com'));
    await tester.longPress(find.text('First'));
    await tester.pumpAndSettle();
    final modal = find.byType(ModalBarrier);
    expect(tester.widget<ModalBarrier>(modal.last).color, const Color(0x99000000));
    expect(find.text('Open in browser?'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(calls.map((call) => call.method), ['chapter', 'opened', 'closed']);
    calls.clear();
    await tester.longPress(find.text('First'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, isFalse);
    await tester.tap(find.text('Source'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Login'));
    await tester.pumpAndSettle();
    expect(calls.map((call) => call.method), ['opened', 'closed', 'browser', 'opened', 'closed', 'action']);
    expect(calls.last.arguments, 'login');
    calls.clear();
    await tester.longPress(find.byType(ImageIcon).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Refresh all'));
    await tester.pumpAndSettle();
    expect(calls.map((call) => call.method), ['opened', 'closed', 'action']);
    expect(calls.last.arguments, 'refresh_all');
    calls.clear();
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('Refresh all'), findsNothing);
    expect(find.text('Login'), findsNothing);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
    await tester.tap(find.text('Replace text'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, 'enable_replace');
    calls.clear();
    final brightness = find.byType(Slider).first;
    expect(tester.widget<Slider>(brightness).onChanged, isNull);
    final left = tester.getCenter(brightness).dx;
    await tester.tap(find.byTooltip('automatic'));
    await tester.tap(find.byTooltip('side'));
    await messenger.handlePlatformMessage(channel.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('state',
        {'automatic': false, 'right': true})), (_) {});
    await tester.pumpAndSettle();
    expect(tester.getCenter(brightness).dx, greaterThan(left));
    tester.widget<Slider>(brightness).onChanged!(123.6);
    tester.widget<Slider>(brightness).onChangeEnd!(123.6);
    await tester.pump();
    expect(calls.map((call) => call.method), ['automatic', 'side', 'brightness', 'saveBrightness']);
    expect(calls.last.arguments, 124);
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
    final slider = find.byType(Slider).last;
    final touch = await tester.startGesture(tester.getCenter(slider));
    await tester.pump();
    expect(calls.map((call) => call.method), ['next']);
    await messenger.handlePlatformMessage(channel.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('state',
        {'seekContext': [7, 'other', 0, 'a', 'page', 3]})), (_) {});
    await tester.pump();
    await touch.up();
    await tester.pumpAndSettle();
    expect(calls.last.method, 'seek');
    expect(calls.last.arguments, [[7, 'book', 0, 'a', 'page', 3], 6]);
    await messenger.handlePlatformMessage(channel.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('state',
        {'previous': true, 'next': false, 'max': 2, 'position': 1, 'auto': true, 'night': true})), (_) {});
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(slider).value, 1);
    expect(find.byTooltip('stop'), findsOneWidget);
    calls.clear();
    await messenger.handlePlatformMessage(channel.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('state', {
        'confirmSeek': true, 'seekContext': [8, 'other', 1, 'b', 'chapter', 3],
      })), (_) {});
    await tester.pumpAndSettle();
    for (final accept in [false, true]) {
      final bar = tester.widget<Slider>(slider);
      bar.onChangeStart!(1);
      bar.onChanged!(2);
      bar.onChangeEnd!(2);
      await tester.pumpAndSettle();
      expect(find.text('Jump to chapter?'), findsOneWidget);
      expect(calls.single.method, 'opened');
      await tester.tap(find.text(accept ? 'Yes' : 'No'));
      await tester.pumpAndSettle();
      if (accept) {
        expect(calls.last.method, 'seek');
        expect(calls.last.arguments, [[8, 'other', 1, 'b', 'chapter', 3], 2, true]);
      } else {
        expect(calls.map((call) => call.method), ['opened', 'closed']);
        expect(tester.widget<Slider>(slider).value, 1);
      }
      calls.clear();
    }
    for (final label in ['上一章', '下一章', '目录', '朗读', '界面', '设置']) {
      await tester.tap(find.text(label));
    }
    await tester.longPress(find.text('朗读'));
    await tester.pumpAndSettle();
    expect(calls.map((call) => call.method), ['previous', ...actions, 'aloudSettings']);
  });
}
