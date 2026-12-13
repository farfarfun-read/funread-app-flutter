import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/auto_read.dart';

void main() {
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
      child: SizedBox(width: 320, height: 138, child: AutoReadPanel()))));
    await tester.pumpAndSettle();
    expect(find.text('46s'), findsOneWidget);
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
