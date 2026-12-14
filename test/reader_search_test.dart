import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/reader_search.dart';

void main() {
  testWidgets('reading search shows updated chapter and dispatches every control', (tester) async {
    const channel = MethodChannel('funread/readerSearch');
    final messenger = tester.binding.defaultBinaryMessenger;
    final icon = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    final calls = <String>[];
    const keys = ['previous', 'next', 'results', 'main', 'exit'];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'background': 0xff222222, 'text': 0xffffffff, 'info': '开篇',
          'labels': {for (final key in keys) key: key}, for (final key in keys) key: icon};
      }
      if (call.method != 'height') calls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Center(child: SizedBox(
      width: 288, height: 100, child: ReaderSearchPanel()))));
    await tester.pumpAndSettle();
    expect(find.text('开篇'), findsOneWidget);
    final title = '结果 2 / 当前章节 ${'𠮷😀' * 30}终';
    await messenger.handlePlatformMessage(channel.name,
      const StandardMethodCodec().encodeMethodCall(MethodCall('info', title)), (_) {});
    await tester.pumpAndSettle();
    expect(find.textContaining('…'), findsOneWidget);
    expect(find.textContaining('终'), findsOneWidget);
    for (final key in keys.take(2)) {
      await tester.tap(find.byTooltip(key));
    }
    for (final label in ['结果', 'main', '退出']) {
      await tester.tap(find.text(label));
    }
    await tester.pumpAndSettle();
    expect(calls, keys);
  });
}
