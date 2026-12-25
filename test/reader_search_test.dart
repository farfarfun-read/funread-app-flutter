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
        return {'background': 0xff222222, 'text': 0xffffffff, 'chapter': '开篇', 'count': 2,
          'open': true, 'revision': 1, 'closing': false, 'arrow': icon,
          'labels': {for (final key in keys) key: key, 'size': '结果', 'content': '正文'}, for (final key in keys) key: icon};
      }
      calls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Center(child: SizedBox(
      width: 288, height: 480, child: ReaderSearchPanel()))));
    await tester.pumpAndSettle();
    expect(calls.removeLast(), 'shown');
    expect(find.textContaining('开篇'), findsOneWidget);
    final title = '${'𠮷😀' * 30}终';
    await messenger.handlePlatformMessage(channel.name,
      const StandardMethodCodec().encodeMethodCall(MethodCall('state', {'chapter': title})), (_) {});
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
    calls.clear();
    await tester.tapAt(tester.getCenter(find.byType(ReaderSearchPanel)));
    await tester.pump();
    expect(calls.single, 'dismiss');
    Future<void> send(Map state) async {
      await messenger.handlePlatformMessage(channel.name,
        const StandardMethodCodec().encodeMethodCall(MethodCall('state', state)), (_) {});
      await tester.pumpAndSettle();
    }
    await send({'closing': true, 'revision': 2});
    expect(calls.last, 'hidden');
    await send({'open': false, 'closing': false});
    expect(find.text('退出'), findsNothing);
    final center = tester.getCenter(find.byType(ReaderSearchPanel));
    for (final dx in [-108.0, 108.0]) {
      await tester.tapAt(center + Offset(dx, 0));
    }
    await tester.pump();
    expect(calls, ['dismiss', 'hidden', 'previous', 'next']);
    await send({'count': 0});
    expect(find.byType(Image), findsNothing);
  });
}
