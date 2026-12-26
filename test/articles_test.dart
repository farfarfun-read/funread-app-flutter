import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/articles.dart';

void main() {
  const channel = MethodChannel('funread/articles');
  const row = {'origin': 'feed', 'link': 'a', 'title': 'First', 'date': 'Monday', 'read': false};
  final pixel = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');

  Map config(int style) => {
    'labels': {'end': 'End', 'error': 'Error', 'retry': 'Again'}, 'failed': 'Details',
    'style': style, 'text': 0xff111111, 'read': 0xff555555, 'secondary': 0xff666666,
    'accent': 0xff224433, 'background': 0xffffffff, 'primary': 0xff224433,
    'placeholder': pixel, 'divider': 0xffeeeeee,
  };

  testWidgets('failed RSS page can retry and open the same link under a new origin', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') return config(0);
      if (call.method == 'ready') return {'rows': [row], 'loading': false, 'more': true};
      calls.add(call);
      if (calls.length == 1) throw PlatformException(code: 'offline', message: 'No connection');
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: ArticlesScreen()));
    await tester.pumpAndSettle();
    expect(calls.single.method, 'more');
    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();
    expect(find.text('No connection'), findsOneWidget);
    await tester.tap(find.text('Again'));
    await tester.pump();
    expect(calls.last.arguments, true);
    await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(
      MethodCall('rows', [{...row, 'origin': 'other'}])), null);
    await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(
      const MethodCall('state', {'loading': false, 'more': false})), null);
    await tester.pumpAndSettle();
    expect(find.text('Details'), findsNothing);
    await tester.tap(find.text('First'));
    expect(calls.last.method, 'read');
    expect(calls.last.arguments, {'origin': 'other', 'link': 'a'});
  });

  for (final style in [0, 1, 2]) {
    testWidgets('RSS layout $style loads the next page, opens and marks read', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') return config(style);
        if (call.method == 'ready') {
          return {'rows': [row], 'loading': false, 'more': true};
        }
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      Future<void> event(String method, Object data) async {
        await messenger.handlePlatformMessage(channel.name,
          channel.codec.encodeMethodCall(MethodCall(method, data)), null);
        await tester.pump();
      }

      await tester.pumpWidget(const MaterialApp(home: ArticlesScreen()));
      await tester.pump();
      await tester.pump();
      expect(calls.single.method, 'more');
      expect(calls.single.arguments, false);
      await event('rows', [
        {...row, 'read': true},
        {...row, 'link': 'b', 'title': 'Second'},
      ]);
      await event('state', {'loading': false, 'more': false});
      await tester.pumpAndSettle();
      final first = find.text('First');
      final second = find.text('Second');
      expect(tester.widget<Text>(first).style!.color, const Color(0xff555555));
      expect(tester.getTopLeft(first).dy == tester.getTopLeft(second).dy, style == 2);
      await tester.tap(second);
      expect(calls.last.method, 'read');
      expect(calls.last.arguments, {'origin': 'feed', 'link': 'b'});
      await tester.tap(find.text('End'));
      expect(calls.last.arguments, true);
      await event('state', {'loading': false, 'more': false, 'error': 'Offline'});
      await tester.tap(find.text('Details'));
      await tester.pumpAndSettle();
      expect(find.text('Offline'), findsOneWidget);
      await tester.tap(find.text('Again'));
      await tester.pump();
      expect(calls.where((c) => c.method == 'more'), hasLength(3));
    });
  }
}
