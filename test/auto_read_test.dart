import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/auto_read.dart';

import 'reader_panel.dart';

void main() {
  testWidgets('read aloud rate, system switch, countdown and playback callbacks', (tester) async {
    const channel = MethodChannel('funread/readAloud');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    int? preset;
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    const actions = ['back', 'forward', 'play', 'pause', 'stop', 'saveTimer', 'reduce', 'add',
      'toc', 'menu', 'background', 'setting'];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'bar': 0xffffffff, 'foreground': 0xff333333, 'accent': 0xff006622,
          'speed': 5, 'timer': 10, 'follow': true, 'paused': true,
          'labels': {'speed': '语速', 'follow': '跟随系统', 'timer': '%d min', 'prev': '上一章', 'next': '下一章',
            for (final action in actions) action: action},
          'icons': {for (final action in actions) action: pixel},
        };
      }
      calls.add(call);
      return call.method == 'pickOption' ? preset : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Align(alignment: Alignment.bottomCenter,
      child: SizedBox(width: 320, height: 221, child: AutoReadPanel.aloud()))));
    await waitForPanel(tester, 11);
    final timer = tester.widget<Slider>(find.byType(Slider).first);
    expect(timer.semanticFormatterCallback!(10), 'saveTimer 10 min');
    expect(find.text('10 min'), findsOneWidget);
    Slider speed() => tester.widget<Slider>(find.byType(Slider).last);
    expect(speed().onChanged, isNull);
    expect(tester.widget<IconButton>(find.byWidgetPredicate(
      (w) => w is IconButton && w.tooltip == 'play')).iconSize, 30);
    expect(tester.getRect(find.byType(Switch)).right -
      tester.getRect(find.text('跟随系统')).right, 44);
    expect(tester.widget<IconButton>(find.byWidgetPredicate(
      (w) => w is IconButton && w.tooltip == 'add')).onPressed, isNull);
    await tester.tap(find.text('跟随系统'));
    await tester.pumpAndSettle();
    expect(calls.single.arguments, false);
    speed().onChanged!(12);
    await tester.pump();
    expect(find.text('1.7'), findsOneWidget);
    expect(calls, hasLength(1));
    speed().onChangeEnd!(12);
    expect(calls.last.arguments, 12);
    for (final (limit, action, label) in [(0.0, 'reduce', '0.5'), (45.0, 'add', '5.0')]) {
      speed().onChanged!(limit);
      speed().onChangeEnd!(limit);
      await tester.pump();
      expect(find.text(label), findsOneWidget);
      expect(tester.widget<IconButton>(find.byWidgetPredicate(
        (w) => w is IconButton && w.tooltip == action)).onPressed, isNull);
      expect(calls.last.arguments, limit.toInt());
    }
    await tester.tap(find.text('跟随系统'));
    await tester.pumpAndSettle();
    expect(speed().onChanged, isNull);
    await tester.tap(find.text('跟随系统'));
    await tester.pumpAndSettle();
    expect(speed().value, 45);
    expect(find.text('5.0'), findsOneWidget);
    await tester.tap(find.byTooltip('play'));
    expect(calls.last.method, 'play');
    for (final call in [const MethodCall('paused', false), const MethodCall('timer', 9)]) {
      await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(call), null);
    }
    await tester.pumpAndSettle();
    expect(find.byTooltip('pause'), findsOneWidget);
    await tester.tap(find.text('9 min'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'pickOption');
    expect(calls.last.arguments, {
      'title': '设定时间', 'items': ['0 分钟', '5 分钟', '10 分钟', '15 分钟', '30 分钟', '60 分钟', '90 分钟', '180 分钟'],
    });
    preset = 6;
    await tester.tap(find.text('9 min'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'timer');
    expect(calls.last.arguments, 90);
    await tester.tap(find.byTooltip('saveTimer'));
    expect(calls.last.method, 'saveTimer');
    expect(calls.last.arguments, 9);
  });

  testWidgets('auto page control previews and commits on release', (tester) async {
    const channel = MethodChannel('funread/autoRead');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    const actions = {'toc': '目录', 'menu': '主菜单', 'stop': '停止', 'setting': '设置'};
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'bar': 0xffffffff, 'foreground': 0xff333333, 'accent': 0xff006622, 'speed': 46,
          'labels': {'speed': '速度', ...actions},
          'icons': {for (final action in actions.keys) action: pixel},
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Align(alignment: Alignment.bottomCenter,
      child: SizedBox(width: 320, height: 129, child: AutoReadPanel()))));
    await waitForPanel(tester, 4);
    expect(find.text('46s'), findsOneWidget);
    final panel = tester.getTopLeft(find.byType(AutoReadPanel));
    expect(tester.getCenter(find.byType(Slider)).dy - panel.dy, 53);
    expect(tester.getSize(find.byType(ImageIcon).first), const Size.square(22));
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.min, 1);
    expect(slider.max, 120);
    slider.onChanged!(98);
    await tester.pump();
    expect(find.text('98s'), findsOneWidget);
    expect(calls, isEmpty);
    slider.onChangeEnd!(98);
    await tester.pumpAndSettle();
    expect(calls.single.method, 'speed');
    expect(calls.single.arguments, 98);
    for (final action in actions.entries) {
      await tester.tap(find.text(action.value));
      expect(calls.last.method, action.key);
    }
  });
}
