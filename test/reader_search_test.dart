import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/reader_surface.dart';
import 'package:funread_app_flutter/reader_search.dart';

void main() {
  testWidgets('menu background covers the system navigation inset only while visible', (tester) async {
    const surface = MethodChannel('funread/readerSurface');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(surface, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(surface, null));
    await tester.pumpWidget(const MaterialApp(home: MediaQuery(
      data: MediaQueryData(viewPadding: EdgeInsets.only(bottom: 24)), child: ReaderSurface())));
    Future<void> navigation(int? color) async {
      await messenger.handlePlatformMessage(surface.name,
        surface.codec.encodeMethodCall(MethodCall('navigation', color)), null);
      await tester.pump();
    }
    const bg = 0xff293744;
    final strip = find.byWidgetPredicate((w) => w is ColoredBox && w.color == const Color(bg));
    await navigation(bg);
    expect(tester.getSize(strip).height, 24);
    expect(tester.getBottomLeft(strip), tester.getBottomLeft(find.byType(ReaderSurface)));
    await navigation(null);
    expect(strip, findsNothing);
  });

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
    const surface = MethodChannel('funread/readerSurface');
    messenger.setMockMethodCallHandler(surface, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(surface, null));
    await tester.pumpWidget(const MaterialApp(home: Center(child: SizedBox(
      width: 288, height: 480, child: ReaderSurface()))));
    Future<void> show(bool visible) async {
      await messenger.handlePlatformMessage(surface.name,
        const StandardMethodCodec().encodeMethodCall(MethodCall('controls', [false, visible])), (_) {});
      await tester.pumpAndSettle();
    }
    expect(find.byType(ReaderSearchPanel), findsNothing);
    await show(true);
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
    await show(false);
    expect(find.byType(ReaderSearchPanel), findsNothing);
    expect(find.byType(ReaderSurface), findsOneWidget);
  });
}
