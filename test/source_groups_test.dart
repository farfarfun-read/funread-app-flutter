import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/source_groups.dart';

void main() {
  for (final rss in [false, true]) {
    testWidgets('source groups use the displayed names and follow Room updates (rss=$rss)', (tester) async {
      const channel = MethodChannel('funread/sourceGroups');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') {
          return {
            'background': 0xffffffff, 'primary': 0xff000000, 'accent': 0xff444444, 'text': 0xff111111,
            'showOk': rss, 'labels': {'title': 'Groups', 'add': 'Add', 'edit': 'Edit', 'delete': 'Delete', 'ok': 'OK'},
            'add': base64Decode(
              'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='),
          };
        }
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(const MaterialApp(home: SourceGroupsPanel()));
      await tester.pumpAndSettle();
      expect(calls.single.method, 'ready');
      Future<void> display(List<String> groups) async {
        await messenger.handlePlatformMessage(channel.name,
          channel.codec.encodeMethodCall(MethodCall('groups', groups)), (_) {});
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byTooltip('Add'));
      expect(calls.last.method, 'add');
      await display(['旧组', '雪😀']);
      await tester.tap(find.text('Edit').last);
      expect(calls.last.method, 'edit');
      expect(calls.last.arguments, '雪😀');
      await display(['新组', '旧组']);
      await tester.tap(find.text('Delete').first);
      expect(calls.last.method, 'delete');
      expect(calls.last.arguments, '新组');
      await display([]);
      expect(find.text('Delete'), findsNothing);
      expect(find.text('OK'), rss ? findsOneWidget : findsNothing);
      if (rss) {
        await tester.tap(find.text('OK'));
        expect(calls.last.method, 'ok');
      }
    });
  }
}
